import AppKit
import SwiftUI

/// The home view: what is playing, or a calm overview of the day, always with
/// the next event and the weather in the last row.
struct MediaView: View {
    @ObservedObject var model: AppModel
    let artwork: ResolvedArtwork

    var body: some View {
        VStack(spacing: 12) {
            Group {
                if model.media.title.isEmpty { MediaStarterView(model: model) }
                else { PlayerView(model: model, artwork: artwork) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            TodayLine(model: model)
        }
    }
}

private struct PlayerView: View {
    @ObservedObject var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let artwork: ResolvedArtwork
    @State private var seekPosition: Double?
    @State private var draftVolume: Double?

    private var media: MediaSnapshot { model.media }
    private var tint: Color { artwork.palette.color }

    var body: some View {
        GeometryReader { proxy in
            HStack(spacing: 18) {
                CoverView(artwork: artwork, cornerRadius: 12)
                    // Video thumbnails keep their wide format.
                    .frame(width: proxy.size.height * min(max(artwork.aspectRatio, 1), 1.55), height: proxy.size.height)
                    .shadow(color: tint.opacity(0.28), radius: 14, y: 3)
                    .scaleEffect(media.isPlaying || reduceMotion ? 1 : 0.95)
                    .animation(reduceMotion ? nil : NooksiMotion.container, value: media.isPlaying)
                VStack(alignment: .leading, spacing: 0) {
                    titles
                    Spacer(minLength: 4)
                    timeline
                    Spacer(minLength: 4)
                    controls
                }
            }
        }
    }

    private var titles: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(media.title)
                .font(NooksiTypography.font(size: 16, weight: .semibold))
                .lineLimit(1)
                .help(media.title)
            Text([media.artist, media.source].filter { !$0.isEmpty }.joined(separator: " · "))
                .font(NooksiTypography.content(size: 12.5))
                .foregroundStyle(PremiumDesignTokens.secondary)
                .lineLimit(1)
        }
        .contentTransition(.opacity)
        .animation(reduceMotion ? nil : NooksiMotion.content, value: media.playbackIdentifier)
    }

    private var timeline: some View {
        TimelineView(.periodic(from: .now, by: media.isPlaying ? 0.5 : 60)) { context in
            let elapsed = seekPosition ?? media.elapsed(at: context.date)
            HStack(spacing: 9) {
                Text(MediaTimeFormatter.string(elapsed)).frame(minWidth: 34, alignment: .leading)
                NooksiSlider(
                    value: media.duration > 0 ? elapsed / media.duration : 0,
                    tint: tint,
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
                    .frame(minWidth: 34, alignment: .trailing)
            }
            .font(NooksiTypography.font(size: 11, weight: .medium).monospacedDigit())
            .foregroundStyle(PremiumDesignTokens.secondary)
        }
    }

    private var controls: some View {
        HStack(spacing: 4) {
            transport("backward.end.fill", size: 15, command: .previous, label: "Vorheriger Titel")
            transport(media.isPlaying ? "pause.fill" : "play.fill", size: 23, command: .playPause, label: media.isPlaying ? "Pause" : "Wiedergabe")
            transport("forward.end.fill", size: 15, command: .next, label: "Nächster Titel")
            Spacer(minLength: 10)
            if model.settings.audio.isEnabled { volume }
        }
        .padding(.leading, -8)
    }

    private func transport(_ symbol: String, size: CGFloat, command: MediaCommand, label: LocalizedStringKey) -> some View {
        Button { model.mediaCommand(command) } label: {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(NooksiIconButtonStyle(role: .tertiary, diameter: 36))
        .disabled(!media.capabilities.contains(command.capability))
        .help(label)
        .accessibilityLabel(label)
    }

    private var volume: some View {
        let level = draftVolume ?? (model.systemAudio.isMuted ? 0 : model.systemVolume)
        return HStack(spacing: 5) {
            if model.settings.audio.showMute {
                Button(action: model.toggleSystemMute) {
                    Image(systemName: level <= 0.001 ? "speaker.slash.fill" : "speaker.wave.3.fill", variableValue: level)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(PremiumDesignTokens.secondary)
                }
                .buttonStyle(NooksiIconButtonStyle(role: .tertiary))
                .help(model.systemAudio.isMuted ? "Ton einschalten" : "Stummschalten")
                .accessibilityLabel(model.systemAudio.isMuted ? "Ton einschalten" : "Stummschalten")
            }
            NooksiSlider(value: level, tint: PremiumDesignTokens.text, label: String(localized: "Lautstärke")) { value, isFinal in
                if model.systemAudio.isMuted, value > 0 { model.toggleSystemMute() }
                draftVolume = isFinal ? nil : value
                model.setSystemVolume(value)
            }
            .frame(width: 84)
            .disabled(!model.systemAudio.canSetVolume)
            if model.settings.audio.showOutputPicker { outputPicker }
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
            Image(systemName: model.systemAudio.transport.symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(PremiumDesignTokens.secondary)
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

/// Shown while nothing plays: the day at a glance and quick ways to start.
private struct MediaStarterView: View {
    @ObservedObject var model: AppModel
    @State private var query = ""
    @FocusState private var isSearching: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            TimelineView(.everyMinute) { context in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(context.date.formatted(date: .omitted, time: .shortened))
                        .font(NooksiTypography.font(size: 38, weight: .semibold).monospacedDigit())
                    Text(context.date.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                        .font(NooksiTypography.content(size: 14))
                        .foregroundStyle(PremiumDesignTokens.secondary)
                    Spacer()
                }
                .lineLimit(1)
            }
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
                .padding(.horizontal, 11)
                .frame(height: 30)
                .background(PremiumDesignTokens.surface2, in: Capsule())
                Button("Spotify") { model.openMediaDestination(.spotify) }
                Button("Music") { model.openMediaDestination(.music) }
            }
            .buttonStyle(NooksiPillButtonStyle())
        }
        .frame(maxHeight: .infinity)
        // Typing must not be interrupted by the pointer drifting away.
        .onChange(of: isSearching) { _, active in model.send(.auxiliarySurfaceChanged(active)) }
        .onDisappear { if isSearching { model.send(.auxiliarySurfaceChanged(false)) } }
    }
}

/// Next event with countdown and join button, plus the weather.
struct TodayLine: View {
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
            HStack(spacing: 8) {
                if model.settings.module(.agenda).isEnabled { agenda(now: context.date) }
                Spacer(minLength: 8)
                if let current = weather.current { WeatherLabel(weather: current).help(current.description) }
            }
            .font(NooksiTypography.font(size: 12, weight: .medium))
        }
        .frame(height: 26)
    }

    @ViewBuilder private func agenda(now: Date) -> some View {
        if calendar.access != .available {
            Button(calendar.access == .notDetermined ? "Kalender verbinden" : "Kalenderfreigabe öffnen") {
                if calendar.access == .notDetermined { Task { await calendar.requestAccess() } }
                else { calendar.openPrivacy() }
            }
            .buttonStyle(NooksiPillButtonStyle())
        } else if let event = AgendaLogic.next(calendar.events, now: now) {
            Button { model.send(.selectModule(.agenda)) } label: {
                HStack(spacing: 8) {
                    Circle().fill(Color(rgb: event.color)).frame(width: 7, height: 7)
                    Text(event.title).lineLimit(1)
                    Text(AgendaLogic.countdown(to: event, now: now))
                        .foregroundStyle(PremiumDesignTokens.secondary)
                        .monospacedDigit()
                        .fixedSize()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(PremiumPressButtonStyle())
            .help("Agenda öffnen")
            if let url = AgendaLogic.joinURL(for: event, now: now) {
                Button("Beitreten") { NSWorkspace.shared.open(url) }
                    .buttonStyle(NooksiPillButtonStyle(tint: PremiumDesignTokens.interactive))
            }
        } else {
            Text("Keine weiteren Termine").foregroundStyle(PremiumDesignTokens.tertiary)
        }
    }
}
