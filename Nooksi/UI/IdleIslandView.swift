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

    private static let edgePadding: CGFloat = 9
    private var height: CGFloat { model.geometry.size.height }
    static let detailWidth: CGFloat = 220
    private var showsDetails: Bool { model.geometry.size.width >= Self.detailWidth }

    static func content(model: AppModel, now: Date) -> AmbientNotchContent? {
        AmbientNotchResolver.resolve(
            mode: model.settings.displaySettings.ambientNotchMode,
            hasPhysicalNotch: model.currentDisplayHasPhysicalNotch,
            media: model.media,
            mediaPausedSince: model.mediaPausedSince,
            events: model.calendar.events,
            enabledModules: model.navigationModules,
            now: now
        )
    }

    var body: some View {
        TimelineView(.everyMinute) { context in
            Group {
                if model.showsVolume {
                    volume.transition(.opacity)
                } else {
                    switch Self.content(model: model, now: context.date) {
                    case .media(let media): mediaRow(media).transition(.opacity)
                    case .agenda(let event): agendaRow(event, now: context.date).transition(.opacity)
                    case .clock: clockRow(context.date).transition(.opacity)
                    case .shortcuts(let modules): shortcutsRow(modules)
                    case nil: Color.clear.allowsHitTesting(false)
                    }
                }
            }
            .padding(.horizontal, CGFloat(model.settings.displaySettings.shoulderWidth) + Self.edgePadding)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .font(NooksiTypography.font(size: 12, weight: .medium))
        .animation(reduceMotion ? nil : NooksiMotion.content, value: model.showsVolume)
        .animation(reduceMotion ? nil : NooksiMotion.content, value: model.isPointerInside)
        .animation(reduceMotion ? nil : NooksiMotion.content, value: model.media.playbackIdentifier)
        .accessibilityElement(children: .contain)
    }

    private func mediaRow(_ media: MediaSnapshot) -> some View {
        HStack(spacing: 8) {
            CoverView(artwork: artwork, cornerRadius: 4.5)
                .frame(width: height - 9, height: height - 9)
                .allowsHitTesting(false)
            if showsDetails {
                Text(media.title)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .opacity(media.isPlaying ? 1 : 0.62)
                    .contentTransition(.opacity)
                    .allowsHitTesting(false)
            }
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
            } else {
                EqualizerBars(color: artwork.palette.color, isPlaying: media.isPlaying)
                    .frame(width: 20, height: max(8, height * 0.48))
            }
        }
    }

    private func playbackButton(_ symbol: String, label: LocalizedStringKey, command: MediaCommand) -> some View {
        Button { model.mediaCommand(command) } label: {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .bold))
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(IdlePlaybackButtonStyle(tint: artwork.palette.color, height: height))
        .help(label)
        .accessibilityLabel(label)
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

    private var volume: some View {
        let level = model.systemAudio.isMuted ? 0 : model.systemVolume
        return HStack(spacing: 9) {
            Image(systemName: level <= 0.001 ? "speaker.slash.fill" : "speaker.wave.3.fill", variableValue: level)
                .frame(width: 20)
            NooksiProgress(value: level).frame(height: 4)
            Text("\(Int((level * 100).rounded()))")
                .monospacedDigit()
                .foregroundStyle(PremiumDesignTokens.secondary)
                .frame(width: 24, alignment: .trailing)
        }
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Lautstärke \(Int((level * 100).rounded())) Prozent")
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
