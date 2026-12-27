import SwiftUI

/// The closed island, exactly as tall as the menu bar. Touching it reveals the
/// playback buttons; everything else passes clicks to the surface below.
struct IdleIslandView: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var calendar: CalendarService
    @ObservedObject private var weather: WeatherService
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let artwork: ResolvedArtwork

    init(model: AppModel, artwork: ResolvedArtwork) {
        self.model = model
        self.artwork = artwork
        _calendar = ObservedObject(wrappedValue: model.calendar)
        _weather = ObservedObject(wrappedValue: model.weather)
    }

    static let edgePadding: CGFloat = 9
    private var height: CGFloat { model.geometry.size.height }
    static let detailWidth: CGFloat = 220
    private var showsDetails: Bool { model.showsIdleDetails }

    static func content(model: AppModel, now: Date) -> AmbientNotchContent? {
        AmbientNotchResolver.resolve(
            mode: model.settings.displaySettings.ambientNotchMode,
            hasPhysicalNotch: model.currentDisplayHasPhysicalNotch,
            media: model.media,
            mediaPausedSince: model.mediaPausedSince,
            timer: model.currentTimer,
            events: model.calendar.events,
            enabledModules: model.navigationModules,
            now: now
        )
    }

    var body: some View {
        TimelineView(.everyMinute) { context in
            Group {
                switch Self.content(model: model, now: context.date) {
                case .media(let media): mediaRow(media).transition(.opacity)
                case .agenda(let event): agendaRow(event, now: context.date).transition(.opacity)
                case .timer(let timer): timerRow(timer).transition(.opacity)
                case .clock: clockRow(context.date).transition(.opacity)
                case .shortcuts(let modules): shortcutsRow(modules)
                case nil: Color.clear.allowsHitTesting(false)
                }
            }
            .padding(.horizontal, CGFloat(model.settings.displaySettings.shoulderWidth) + Self.edgePadding)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .font(NooksiTypography.font(size: 12, weight: .medium))
        .animation(reduceMotion ? nil : NooksiMotion.content, value: model.isPointerInside)
        .animation(reduceMotion ? nil : NooksiMotion.content, value: model.media.playbackIdentifier)
        .animation(reduceMotion ? nil : NooksiMotion.content, value: model.currentTimer?.id)
        .accessibilityElement(children: .contain)
    }

    private func mediaRow(_ media: MediaSnapshot) -> some View {
        // Cover, title and bars belong to MediaHeroView.
        HStack(spacing: 8) {
            Spacer(minLength: 0)
            // Both buttons appear together, so neither moves under the pointer.
            if model.isPointerInside || !media.isPlaying {
                HStack(spacing: 0) {
                    playbackButton(media.isPlaying ? "pause.fill" : "play.fill", label: media.isPlaying ? "Pause" : "Wiedergabe", command: .playPause)
                    if showsDetails {
                        playbackButton("forward.end.fill", label: "Nächster Titel", command: .next)
                    }
                }
                .padding(.trailing, NotchGeometry.idleControlInset - Self.edgePadding)
                .transition(.opacity.combined(with: .scale(scale: 0.8, anchor: .trailing)))
            }
        }
    }

    private func playbackButton(_ symbol: String, label: LocalizedStringKey, command: MediaCommand) -> some View {
        IdlePlaybackButton(symbol: symbol, label: label, tint: artwork.palette.color, height: height) { model.mediaCommand(command) }
    }

    private func agendaRow(_ event: CalendarEventSnapshot, now: Date) -> some View {
        HStack(spacing: 8) {
            Circle().fill(Color(rgb: event.color)).frame(width: 7, height: 7)
            if showsDetails { Text(event.title).lineLimit(1) }
            Spacer(minLength: 4)
            Text(AgendaLogic.countdown(to: event, now: now))
                .foregroundStyle(PremiumDesignTokens.secondary)
                .monospacedDigit()
                .lineLimit(1)
                .fixedSize()
        }
        .allowsHitTesting(false)
    }

    private func timerRow(_ activity: ActivityDescriptor) -> some View {
        HStack(spacing: 6) {
            Image(systemName: activity.status == .paused ? "pause.fill" : "timer")
                .foregroundStyle(PremiumDesignTokens.secondary)
            if showsDetails {
                Text(activity.status == .paused ? "Pausiert" : "Timer").lineLimit(1)
            }
            Spacer(minLength: 4)
            TimerRemainingText(activity: activity)
        }
        .allowsHitTesting(false)
    }

    private func clockRow(_ now: Date) -> some View {
        HStack(spacing: 6) {
            Text(now.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))
                .lineLimit(1)
            Spacer(minLength: 4)
            if let weather = weather.current {
                WeatherLabel(weather: weather)
            } else {
                Text(now.formatted(date: .omitted, time: .shortened)).monospacedDigit()
            }
        }
        .allowsHitTesting(false)
    }

    private func shortcutsRow(_ modules: [NotchModule]) -> some View {
        HStack(spacing: 6) {
            ForEach(modules, id: \.self) { module in
                Button { model.send(.openExpanded(module)) } label: {
                    Image(systemName: module.symbol)
                        .frame(width: 34, height: height)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PremiumPressButtonStyle())
                .help(module.title)
                .accessibilityLabel(module.title)
            }
        }
    }
}

/// The closed island on a Mac with a camera housing: one small element on each
/// side and nothing below, so it takes no more height than the housing.
struct HousingSidesView: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var calendar: CalendarService
    @ObservedObject private var weather: WeatherService
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let artwork: ResolvedArtwork

    init(model: AppModel, artwork: ResolvedArtwork) {
        self.model = model
        self.artwork = artwork
        _calendar = ObservedObject(wrappedValue: model.calendar)
        _weather = ObservedObject(wrappedValue: model.weather)
    }

    var body: some View {
        TimelineView(.everyMinute) { context in
            HStack(spacing: 0) {
                side(model.notchAccessories.leading, now: context.date)
                Color.clear.frame(width: model.currentNotchSize.width).allowsHitTesting(false)
                side(model.notchAccessories.trailing, now: context.date)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // Pauses and events also run out without any other change.
            .onChange(of: context.date) { _, now in model.updateNotchAccessories(now: now) }
        }
        .font(NooksiTypography.font(size: 12, weight: .semibold))
        .animation(reduceMotion ? nil : NooksiMotion.content, value: model.media.isPlaying)
        .accessibilityElement(children: .contain)
    }

    private func side(_ accessory: NotchAccessory, now: Date) -> some View {
        element(accessory, now: now)
            .frame(width: accessory.width, height: model.currentNotchSize.height)
    }

    @ViewBuilder private func element(_ accessory: NotchAccessory, now: Date) -> some View {
        let height = model.currentNotchSize.height
        let isPlaying = model.media.isPlaying
        switch accessory {
        case .none:
            Color.clear.allowsHitTesting(false)
        case .waveform:
            EqualizerBars(color: artwork.palette.color, isPlaying: isPlaying)
                .frame(width: 20, height: 14)
                .opacity(isPlaying ? 1 : 0.6)
                .allowsHitTesting(false)
        case .cover:
            CoverView(artwork: artwork, cornerRadius: 5)
                .frame(width: min(22, height - 9), height: min(22, height - 9))
                .opacity(isPlaying ? 1 : 0.6)
                .allowsHitTesting(false)
        case .playPause:
            IdlePlaybackButton(
                symbol: isPlaying ? "pause.fill" : "play.fill", label: isPlaying ? "Pause" : "Wiedergabe",
                tint: artwork.palette.color, height: height
            ) { model.mediaCommand(.playPause) }
        case .next:
            IdlePlaybackButton(symbol: "forward.end.fill", label: "Nächster Titel", tint: artwork.palette.color, height: height) {
                model.mediaCommand(.next)
            }
        case .agenda:
            if let event = AmbientNotchResolver.nextEvent(calendar.events, now: now) {
                Button { model.send(.openExpanded(.agenda)) } label: {
                    HStack(spacing: 5) {
                        Circle().fill(Color(rgb: event.color)).frame(width: 6, height: 6)
                        Text(Self.shortTime(to: event, now: now)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PremiumPressButtonStyle())
                .help(event.title)
                .accessibilityLabel("\(event.title), \(AgendaLogic.countdown(to: event, now: now))")
            }
        case .weather:
            if let current = weather.current { WeatherLabel(weather: current).allowsHitTesting(false) }
        case .timer:
            if let timer = model.currentTimer {
                HStack(spacing: 4) {
                    Image(systemName: timer.status == .paused ? "pause.fill" : "timer").font(.system(size: 11, weight: .semibold))
                    TimerRemainingText(activity: timer)
                }
                .allowsHitTesting(false)
            }
        }
    }

    /// "Jetzt", "12 min" or the start time; there is no room for more.
    static func shortTime(to event: CalendarEventSnapshot, now: Date) -> String {
        if event.start <= now { return String(localized: "Jetzt") }
        let minutes = Int(ceil(event.start.timeIntervalSince(now) / 60))
        return minutes < 60 ? "\(minutes) min" : event.start.formatted(date: .omitted, time: .shortened)
    }
}

/// Counts down every second, and not at all while the timer is paused.
struct TimerRemainingText: View {
    let activity: ActivityDescriptor

    var body: some View {
        TimelineView(.periodic(from: .now, by: activity.status == .paused ? 3_600 : 1)) { context in
            Text(MediaTimeFormatter.string(activity.timer?.remaining(at: context.date) ?? 0))
                .monospacedDigit()
                .lineLimit(1)
                .fixedSize()
        }
    }
}

struct IdlePlaybackButton: View {
    let symbol: String
    let label: LocalizedStringKey
    let tint: Color
    let height: CGFloat
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .bold))
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(IdlePlaybackButtonStyle(tint: tint, height: height))
        .help(label)
        .accessibilityLabel(label)
    }
}

/// The whole height and width react, not just the small glyph.
private struct IdlePlaybackButtonStyle: ButtonStyle {
    let tint: Color
    let height: CGFloat

    func makeBody(configuration: Configuration) -> some View {
        Label(configuration: configuration, tint: tint, height: height)
    }

    private struct Label: View {
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        let configuration: ButtonStyleConfiguration
        let tint: Color
        let height: CGFloat
        @State private var hovering = false

        var body: some View {
            configuration.label
                .foregroundStyle(hovering ? Color.white : tint)
                .scaleEffect(configuration.isPressed && !reduceMotion ? 0.8 : 1)
                .frame(width: NotchGeometry.idleControlWidth, height: height)
                .background {
                    Capsule().fill(Color.white.opacity(configuration.isPressed ? 0.24 : (hovering ? 0.14 : 0)))
                        .padding(.vertical, 4).padding(.horizontal, 1)
                }
                .contentShape(Rectangle())
                .onHover { hovering = $0 }
                .animation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 0.6), value: configuration.isPressed)
                .animation(reduceMotion ? nil : NooksiMotion.press, value: hovering)
        }
    }
}

struct WeatherLabel: View {
    let weather: WeatherSnapshot

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: weather.symbol).symbolRenderingMode(.multicolor)
            Text(weather.temperatureText).monospacedDigit()
        }
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(weather.description), \(weather.temperatureText)")
    }
}

/// The cover, or a quiet placeholder while there is none.
struct CoverView: View {
    let artwork: ResolvedArtwork
    let cornerRadius: CGFloat

    var body: some View {
        // The overlay keeps wide covers from influencing the layout.
        Color.white.opacity(0.09)
            .overlay {
                if let image = artwork.image {
                    Image(nsImage: image).resizable().interpolation(.high).scaledToFill()
                } else {
                    Image(systemName: "music.note")
                        .resizable().scaledToFit()
                        .fontWeight(.semibold)
                        .scaleEffect(0.46)
                        .foregroundStyle(PremiumDesignTokens.tertiary)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .accessibilityHidden(true)
    }
}

extension Color {
    init(rgb: [Double]) {
        self = rgb.count >= 3 ? Color(red: rgb[0], green: rgb[1], blue: rgb[2]) : PremiumDesignTokens.interactive
    }
}
