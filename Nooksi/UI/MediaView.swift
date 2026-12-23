import AppKit
import SwiftUI

/// The overview: the player, or the time and a search, with the day beside it.
struct MediaView: View {
    @ObservedObject var model: AppModel
    let artwork: ResolvedArtwork

    /// Narrow islands and switched-off modules leave the player on its own.
    static func showsToday(model: AppModel) -> Bool {
        model.geometry.size.width >= 580 && (model.settings.module(.agenda).isEnabled || model.settings.weather.isEnabled)
    }

    var body: some View {
        HStack(alignment: .top, spacing: IslandLayout.columnSpacing) {
            Group {
                if model.media.title.isEmpty { MediaStarterView(model: model) }
                else { PlayerView(model: model, artwork: artwork) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            if Self.showsToday(model: model) {
                TodayCard(model: model).frame(width: IslandLayout.todayWidth)
            }
        }
    }
}

/// Cover, title and bars exist once and glide between the closed and the open
/// island with the same spring as the island itself.
struct MediaHeroView: View {
    @ObservedObject var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let artwork: ResolvedArtwork
    let size: CGSize

    private static let titleSize: CGFloat = 16
    private static let idleTitleSize: CGFloat = 12
    private static let barsWidth: CGFloat = 20

    private var isOpen: Bool { if case .expanded = model.state { true } else { false } }
    private var shoulder: Double { model.settings.displaySettings.shoulderWidth }

    private var isVisible: Bool {
        guard !model.media.title.isEmpty else { return false }
        switch model.state {
        case .idle:
            guard !model.showsVolume, !model.currentDisplayHasPhysicalNotch else { return false }
            if case .media = IdleIslandView.content(model: model, now: Date()) { return true }
            return false
        case .expanded(let module): return module == .media
        case .glance: return false
        }
    }

    var body: some View {
        let frames = isOpen ? openFrames : idleFrames
        let showsControls = !isOpen && (model.isPointerInside || !model.media.isPlaying)
        ZStack(alignment: .topLeading) {
            CoverView(artwork: artwork, cornerRadius: isOpen ? 12 : 4.5)
                .shadow(color: .black.opacity(isOpen ? 0.45 : 0), radius: 14, y: 6)
                .scaleEffect(isOpen && !model.media.isPlaying && !reduceMotion ? 0.94 : 1)
                .frame(width: frames.cover.width, height: frames.cover.height)
                .offset(x: frames.cover.minX, y: frames.cover.minY)
            // One size, scaled: text glides instead of being laid out again.
            Text(model.media.title)
                .font(NooksiTypography.font(size: Self.titleSize, weight: .semibold))
                .lineLimit(1)
                .contentTransition(.opacity)
                .frame(width: max(0, frames.title.width / frames.titleScale), height: frames.title.height, alignment: .leading)
                .scaleEffect(frames.titleScale, anchor: .leading)
                .opacity(model.media.isPlaying || isOpen ? 1 : 0.66)
                .opacity(!isOpen && size.width < IdleIslandView.detailWidth ? 0 : 1)
                .offset(x: frames.title.minX, y: frames.title.minY)
            EqualizerBars(color: isOpen ? .white.opacity(0.85) : artwork.palette.color, isPlaying: model.media.isPlaying)
                .frame(width: Self.barsWidth, height: 14)
                .opacity(showsControls || (isOpen && !model.media.isPlaying) ? 0 : 1)
                .offset(x: frames.bars.x, y: frames.bars.y)
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .opacity(isVisible ? 1 : 0)
        .animation(reduceMotion ? nil : NooksiMotion.content, value: isVisible)
        .animation(reduceMotion ? nil : NooksiMotion.content, value: showsControls)
        .animation(reduceMotion ? nil : NooksiMotion.container, value: model.media.isPlaying)
        .animation(reduceMotion ? nil : NooksiMotion.crossfade, value: model.media.playbackIdentifier)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private struct Frames { var cover: CGRect; var title: CGRect; var titleScale: CGFloat; var bars: CGPoint }

    private var idleFrames: Frames {
        let edge = CGFloat(shoulder) + IdleIslandView.edgePadding
        let side = max(0, size.height - 9)
        let titleX = edge + side + 8
        let controls = model.isPointerInside || !model.media.isPlaying
            ? model.idleControlsWidth : edge + Self.barsWidth
        return .init(
            cover: CGRect(x: edge, y: 4.5, width: side, height: side),
            title: CGRect(x: titleX, y: (size.height - 20) / 2, width: size.width - titleX - controls - 8, height: 20),
            titleScale: Self.idleTitleSize / Self.titleSize,
            bars: CGPoint(x: size.width - edge - Self.barsWidth, y: (size.height - 14) / 2)
        )
    }

    private var openFrames: Frames {
        let padding = IslandLayout.horizontalPadding(shoulderWidth: shoulder)
        let height = IslandLayout.coverHeight(islandHeight: size.height)
        let cover = CGRect(x: padding, y: IslandLayout.contentTop, width: PlayerView.coverWidth(artwork, height: height), height: height)
        var trailing = size.width - padding
        if MediaView.showsToday(model: model) { trailing -= IslandLayout.todayWidth + IslandLayout.columnSpacing }
        let titleX = cover.maxX + PlayerView.coverSpacing
        return .init(
            cover: cover,
            title: CGRect(x: titleX, y: cover.midY - 21, width: trailing - titleX - Self.barsWidth - 8, height: 20),
            titleScale: 1,
            bars: CGPoint(x: trailing - Self.barsWidth, y: cover.midY - 18)
        )
    }
}

struct PlayerView: View {
    static let coverSpacing: CGFloat = 14
    @ObservedObject var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let artwork: ResolvedArtwork
    @State private var seekPosition: Double?
    @State private var draftVolume: Double?

    private var media: MediaSnapshot { model.media }

    /// Video thumbnails keep their wide format.
    static func coverWidth(_ artwork: ResolvedArtwork, height: CGFloat) -> CGFloat {
        height * min(max(artwork.aspectRatio, 1), 1.6)
    }

    var body: some View {
        let coverHeight = IslandLayout.coverHeight(islandHeight: model.geometry.size.height)
        VStack(alignment: .leading, spacing: 0) {
            Text([media.artist, media.source].filter { !$0.isEmpty }.joined(separator: " · "))
                .font(NooksiTypography.content(size: 13))
                .foregroundStyle(PremiumDesignTokens.secondary)
                .lineLimit(1)
                .contentTransition(.opacity)
                .animation(reduceMotion ? nil : NooksiMotion.content, value: media.playbackIdentifier)
                .padding(.top, coverHeight / 2 + 2)
                .padding(.leading, Self.coverWidth(artwork, height: coverHeight) + Self.coverSpacing)
                .frame(maxWidth: .infinity, minHeight: coverHeight, maxHeight: coverHeight, alignment: .topLeading)
                .contentShape(Rectangle())
                .help(media.title)
                .accessibilityLabel("\(media.title), \(media.artist)")
            Spacer(minLength: 0)
            timeline
            controls
        }
    }

    private var timeline: some View {
        TimelineView(.periodic(from: .now, by: media.isPlaying ? 0.5 : 60)) { context in
            let elapsed = seekPosition ?? media.elapsed(at: context.date)
            HStack(spacing: 10) {
                Text(MediaTimeFormatter.string(elapsed))
                NooksiSlider(
                    value: media.duration > 0 ? elapsed / media.duration : 0,
                    tint: .white.opacity(0.92),
                    label: String(localized: "Wiedergabeposition")
                ) { value, isFinal in
                    let position = value * media.duration
                    if isFinal {
                        model.mediaCommand(.seek(position))
                        seekPosition = nil
                    } else {
                        seekPosition = position
                    }
                }
                .disabled(media.duration <= 0 || !media.capabilities.contains(.seek))
                Text(media.duration > 0 ? "−" + MediaTimeFormatter.string(max(0, media.duration - elapsed)) : "Live")
            }
            .font(NooksiTypography.font(size: 11, weight: .medium).monospacedDigit())
            .foregroundStyle(PremiumDesignTokens.secondary)
        }
        .frame(height: 24)
    }

    /// The transport sits in the exact centre, whatever stands beside it.
    private var controls: some View {
        ZStack {
            HStack(spacing: 10) {
                transport("backward.fill", size: 17, diameter: 38, command: .previous, label: "Vorheriger Titel")
                transport(media.isPlaying ? "pause.fill" : "play.fill", size: 29, diameter: 50, command: .playPause, label: media.isPlaying ? "Pause" : "Wiedergabe")
                transport("forward.fill", size: 17, diameter: 38, command: .next, label: "Nächster Titel")
            }
            if model.settings.audio.isEnabled {
                HStack(spacing: 0) {
                    volume
                    Spacer(minLength: 0)
                    if model.settings.audio.showOutputPicker { outputPicker }
                }
            }
        }
        .frame(height: 50)
    }

    private func transport(_ symbol: String, size: CGFloat, diameter: CGFloat, command: MediaCommand, label: LocalizedStringKey) -> some View {
        Button { model.mediaCommand(command) } label: {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(NooksiIconButtonStyle(role: .tertiary, diameter: diameter))
        .disabled(!media.capabilities.contains(command.capability))
        .help(label)
        .accessibilityLabel(label)
    }

    private var volume: some View {
        let level = draftVolume ?? (model.systemAudio.isMuted ? 0 : model.systemVolume)
        return HStack(spacing: 4) {
            Button(action: model.toggleSystemMute) {
                Image(systemName: level <= 0.001 ? "speaker.slash.fill" : "speaker.wave.3.fill", variableValue: level)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.8))
                    .frame(width: 20, height: 26, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PremiumPressButtonStyle())
            .disabled(!model.settings.audio.showMute)
            .help(model.systemAudio.isMuted ? "Ton einschalten" : "Stummschalten")
            .accessibilityLabel(model.systemAudio.isMuted ? "Ton einschalten" : "Stummschalten")
            NooksiSlider(value: level, tint: .white.opacity(0.8), label: String(localized: "Lautstärke")) { value, isFinal in
                if model.systemAudio.isMuted, value > 0 { model.toggleSystemMute() }
                draftVolume = isFinal ? nil : value
                model.setSystemVolume(value)
            }
            .frame(width: 62)
            .disabled(!model.systemAudio.canSetVolume)
        }
    }

    private var outputPicker: some View {
        Menu {
            ForEach(model.audioOutputDevices) { device in
                Toggle(device.name, isOn: Binding(
                    get: { device.id == model.systemAudio.deviceID },
                    set: { _ in model.selectAudioOutput(device.id) }
                ))
            }
        } label: {
            Image(systemName: "airplay.audio")
                .font(.system(size: 12, weight: .semibold))
                .quietSymbol()
                .frame(width: 27, height: 27)
                .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Audioausgabe: \(model.systemAudio.deviceName)")
        .accessibilityLabel("Audioausgabe")
    }
}

/// Shown while nothing plays: the time and quick ways to start something.
private struct MediaStarterView: View {
    @ObservedObject var model: AppModel
    @State private var query = ""
    @FocusState private var isSearching: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            TimelineView(.everyMinute) { context in
                VStack(alignment: .leading, spacing: 0) {
                    Text(context.date.formatted(date: .omitted, time: .shortened))
                        .font(NooksiTypography.font(size: 54, weight: .semibold).monospacedDigit())
                        .tracking(-1.5)
                    Text(MediaView.showsToday(model: model)
                        ? String(localized: "Gerade läuft nichts")
                        : context.date.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                        .font(NooksiTypography.content(size: 13))
                        .foregroundStyle(PremiumDesignTokens.secondary)
                }
                .lineLimit(1)
            }
            Spacer(minLength: 8)
            HStack(spacing: 8) {
                HStack(spacing: 7) {
                    Image(systemName: "magnifyingglass").foregroundStyle(PremiumDesignTokens.tertiary)
                    TextField("YouTube durchsuchen", text: $query)
                        .textFieldStyle(.plain)
                        .focused($isSearching)
                        .onSubmit {
                            model.searchYouTube(query)
                            query = ""
                            isSearching = false
                        }
                }
                .font(NooksiTypography.content(size: 13))
                .padding(.horizontal, 12)
                .frame(height: 32)
                .background(Color.white.opacity(isSearching ? 0.14 : 0.09), in: Capsule())
                Button("Spotify") { model.openMediaDestination(.spotify) }
                Button("Music") { model.openMediaDestination(.music) }
            }
            .buttonStyle(NooksiPillButtonStyle())
        }
        // Typing must not be interrupted by the pointer drifting away.
        .onChange(of: isSearching) { _, active in model.send(.auxiliarySurfaceChanged(active)) }
        .onDisappear { if isSearching { model.send(.auxiliarySurfaceChanged(false)) } }
    }
}

/// The day beside the player: date, weather and the next two events.
struct TodayCard: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var calendar: CalendarService
    @ObservedObject private var weather: WeatherService

    init(model: AppModel) {
        self.model = model
        _calendar = ObservedObject(wrappedValue: model.calendar)
        _weather = ObservedObject(wrappedValue: model.weather)
    }

    var body: some View {
        TimelineView(.everyMinute) { context in
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .center, spacing: 8) {
                    Text(context.date.formatted(.dateTime.day()))
                        .font(NooksiTypography.font(size: 30, weight: .semibold).monospacedDigit())
                    VStack(alignment: .leading, spacing: 0) {
                        Text(context.date.formatted(.dateTime.weekday(.wide)))
                            .font(NooksiTypography.font(size: 12, weight: .semibold))
                        Text(context.date.formatted(.dateTime.month(.wide)))
                            .font(NooksiTypography.content(size: 12))
                            .foregroundStyle(PremiumDesignTokens.secondary)
                    }
                    Spacer(minLength: 0)
                    if let current = weather.current {
                        WeatherLabel(weather: current)
                            .font(NooksiTypography.font(size: 13, weight: .semibold))
                            .help(current.description)
                    }
                }
                .lineLimit(1)
                if model.settings.module(.agenda).isEnabled { agenda(now: context.date) }
                Spacer(minLength: 0)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        // The inner radius follows the outer corner of the island.
        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    @ViewBuilder private func agenda(now: Date) -> some View {
        let events = AgendaLogic.upcoming(calendar.events, now: now, limit: 2)
        if calendar.access != .available {
            Button(calendar.access == .notDetermined ? "Kalender verbinden" : "Kalenderfreigabe öffnen") {
                if calendar.access == .notDetermined { Task { await calendar.requestAccess() } }
                else { calendar.openPrivacy() }
            }
            .buttonStyle(NooksiPillButtonStyle())
        } else if events.isEmpty {
            Text("Keine weiteren Termine")
                .font(NooksiTypography.content(size: 12))
                .foregroundStyle(PremiumDesignTokens.secondary)
        } else {
            ForEach(events) { event in
                HStack(spacing: 8) {
                    Button {
                        model.agendaDay.date = event.start
                        model.send(.selectModule(.agenda))
                    } label: {
                        HStack(spacing: 8) {
                            Capsule().fill(Color(rgb: event.color)).frame(width: 3, height: 28)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(event.title).font(NooksiTypography.font(size: 12, weight: .semibold))
                                Text(AgendaLogic.countdown(to: event, now: now))
                                    .font(NooksiTypography.content(size: 11).monospacedDigit())
                                    .foregroundStyle(PremiumDesignTokens.secondary)
                            }
                            .lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PremiumPressButtonStyle())
                    .help(event.title)
                    if let url = AgendaLogic.joinURL(for: event, now: now) {
                        Button { NSWorkspace.shared.open(url) } label: {
                            Image(systemName: "video.fill").font(.system(size: 11, weight: .semibold)).foregroundStyle(.white)
                                .frame(width: 28, height: 26).background(Color.green.opacity(0.75), in: Capsule())
                        }
                        .buttonStyle(PremiumPressButtonStyle())
                        .help("Beitreten")
                        .accessibilityLabel("Beitreten")
                    }
                }
            }
        }
    }
}
