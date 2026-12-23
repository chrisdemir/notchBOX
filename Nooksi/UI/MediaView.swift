import AppKit
import SwiftUI

struct MediaView: View {
    @ObservedObject var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let expanded: Bool
    let namespace: Namespace.ID
    let layout: NotchLayoutMetrics

    @State private var seekValue: Double?
    @State private var artworkPalette = ArtworkPalette.fallback
    @State private var searchQuery = ""
    @FocusState private var isSearchFocused: Bool

    var body: some View {
        Group {
            if model.media.title.isEmpty {
                emptyState
            } else if expanded {
                expandedPlayer
            } else {
                compactPlayer
            }
        }
        .task(id: artworkRevision) {
            let palette = ArtworkPaletteResolver.shared.palette(
                for: artworkRevision,
                data: model.media.artworkData
            )
            if reduceMotion {
                artworkPalette = palette
            } else {
                withAnimation(NooksiMotion.crossfade) { artworkPalette = palette }
            }
        }
        .task(id: model.mediaSearchFocusRequest) {
            guard let request = model.mediaSearchFocusRequest,
                  expanded,
                  model.media.title.isEmpty,
                  model.hasCompletedInitialMediaLookup else { return }
            await Task.yield()
            isSearchFocused = true
            model.consumeMediaSearchFocusRequest(request)
        }
    }

    private var emptyState: some View {
        Group {
            if !model.hasCompletedInitialMediaLookup {
                loadingState
            } else if expanded {
                expandedStarter
            } else {
                compactStarter
            }
        }
        .foregroundStyle(PremiumDesignTokens.text)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .contain)
    }

    private var loadingState: some View {
        VStack(spacing: 7) {
            Spacer(minLength: 0)
            ProgressView()
                .controlSize(.small)
                .tint(PremiumDesignTokens.interactive)
            Text("Medien werden gesucht …")
                .font(NooksiTypography.content(size: expanded ? 14 : 12, weight: .semibold))
            Spacer(minLength: 0)
        }
    }

    private var expandedStarter: some View {
        VStack(spacing: layout.layoutClass == .narrow ? 7 : 9) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Etwas abspielen")
                        .font(NooksiTypography.content(size: 15, weight: .semibold))
                    Text("Suche auf YouTube oder öffne deine Musik-App.")
                        .font(NooksiTypography.content(size: 10.5))
                        .foregroundStyle(PremiumDesignTokens.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                sourcePill
            }

            mediaSearchField

            HStack(spacing: 7) {
                GlassEffectContainer(spacing: 7) {
                    HStack(spacing: 7) {
                        launchAction("Spotify öffnen", symbol: "music.note") {
                            model.openMediaDestination(.spotify)
                        }
                        launchAction("Music öffnen", symbol: "music.quarternote.3") {
                            model.openMediaDestination(.music)
                        }
                    }
                }
                Spacer(minLength: 4)
                launcherIcon("arrow.clockwise", label: "Medien erneut suchen") {
                    model.mediaHub.refresh()
                }
            }
        }
        .padding(.horizontal, layout.layoutClass == .narrow ? 10 : 12)
        .padding(.vertical, layout.layoutClass == .narrow ? 8 : 10)
        .nooksiGlassSurface(
            cornerRadius: layout.layoutClass == .narrow ? 14 : PremiumDesignTokens.glassRadius,
            strength: model.settings.displaySettings.materialStrength
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
    }

    private var compactStarter: some View {
        HStack(spacing: 9) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text("Bereit für Musik")
                        .font(NooksiTypography.content(size: 12.5, weight: .semibold))
                        .lineLimit(1)
                    sourcePill
                }
                Text("Spotify öffnen oder YouTube durchsuchen")
                    .font(NooksiTypography.content(size: 9.5))
                    .foregroundStyle(PremiumDesignTokens.tertiary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            GlassEffectContainer(spacing: 5) {
                HStack(spacing: 5) {
                    launcherIcon("music.note", label: "Spotify öffnen") {
                        model.openMediaDestination(.spotify)
                    }
                    launcherIcon("magnifyingglass", label: "YouTube durchsuchen") {
                        model.presentMediaSearch()
                    }
                }
            }
        }
        .padding(.horizontal, layout.layoutClass == .narrow ? 9 : 11)
        .padding(.vertical, 9)
        .nooksiGlassSurface(
            cornerRadius: 14,
            strength: model.settings.displaySettings.materialStrength
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
    }

    private var mediaSearchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(PremiumDesignTokens.secondary)
                .accessibilityHidden(true)

            TextField("YouTube durchsuchen", text: $searchQuery)
                .textFieldStyle(.plain)
                .font(NooksiTypography.content(size: 12))
                .focused($isSearchFocused)
                .onSubmit(submitYouTubeSearch)

            Button(action: submitYouTubeSearch) {
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 10, weight: .semibold))
                    .frame(width: 20, height: 20)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(PremiumDesignTokens.secondary)
            .help("Auf YouTube suchen")
            .accessibilityLabel("Auf YouTube suchen")
        }
        .padding(.horizontal, 10)
        .frame(height: layout.layoutClass == .narrow ? 32 : 34)
        .background(PremiumDesignTokens.surface2, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(PremiumDesignTokens.hairline, lineWidth: 1)
        }
    }

    private func launchAction(
        _ title: LocalizedStringKey,
        symbol: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(NooksiTypography.content(size: 10.5, weight: .medium))
                .padding(.horizontal, 9)
                .frame(height: 27)
        }
        .buttonStyle(.glass)
        .controlSize(.small)
    }

    private func launcherIcon(
        _ symbol: String,
        label: LocalizedStringKey,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            NooksiSymbol(name: symbol, role: .tertiary, compact: true)
        }
        .buttonStyle(NooksiGlassIconButtonStyle(role: .tertiary, compact: true))
        .help(label)
        .accessibilityLabel(label)
    }

    private func submitYouTubeSearch() {
        let query = searchQuery
        searchQuery = ""
        isSearchFocused = false
        model.searchYouTube(query)
    }

    private var expandedPlayer: some View {
        VStack(spacing: 0) {
            Spacer(minLength: layout.layoutClass == .narrow ? 0 : 8)

            VStack(spacing: 8) {
                if layout.layoutClass == .narrow {
                    HStack(spacing: 10) {
                        metadataBlock(expanded: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        VStack(alignment: .trailing, spacing: 4) {
                            transportControls(compact: true)
                            outputPicker
                        }
                    }
                } else {
                    HStack(spacing: layout.controlSpacing) {
                        metadataBlock(expanded: true)
                            .frame(maxWidth: .infinity, alignment: .leading)

                        transportControls(compact: false)

                        GlassEffectContainer(spacing: NooksiControlTokens.controlSpacing) {
                            HStack(spacing: NooksiControlTokens.controlSpacing) {
                                MediaVolumeControl(
                                    value: displayedVolume,
                                    isMuted: model.media.capabilities.contains(.volume)
                                        ? displayedVolume <= 0.001
                                        : model.systemAudio.isMuted,
                                    tint: artworkPalette.color,
                                    setValue: setDisplayedVolume,
                                    toggleMute: toggleDisplayedMute
                                )
                                outputPicker
                            }
                        }
                    }
                }

                expandedTimeline
                    .matchedGeometryEffect(id: "media.progress", in: namespace)
            }
            .padding(.horizontal, layout.layoutClass == .narrow ? 10 : 13)
            .padding(.vertical, layout.layoutClass == .narrow ? 8 : 11)
            .nooksiGlassSurface(
                cornerRadius: layout.layoutClass == .narrow ? 14 : PremiumDesignTokens.glassRadius,
                strength: model.settings.displaySettings.materialStrength
            )
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .foregroundStyle(PremiumDesignTokens.text)
    }

    private var expandedTimeline: some View {
        TimelineView(.periodic(from: .now, by: 0.25)) { context in
            VStack(spacing: 2) {
                Slider(
                    value: Binding(
                        get: { seekValue ?? displayedElapsed(at: context.date) },
                        set: { seekValue = $0 }
                    ),
                    in: 0...max(model.media.duration, 1),
                    onEditingChanged: { editing in
                        if !editing, let value = seekValue {
                            model.mediaCommand(.seek(value))
                            seekValue = nil
                        }
                    }
                )
                .controlSize(.mini)
                .tint(artworkPalette.color)
                .disabled(!model.media.capabilities.contains(.seek) || model.media.duration <= 0)

                HStack {
                    Text(MediaTimeFormatter.string(seekValue ?? displayedElapsed(at: context.date)))
                    Spacer()
                    Text("−" + MediaTimeFormatter.string(max(0, model.media.duration - (seekValue ?? displayedElapsed(at: context.date)))))
                }
                .font(NooksiTypography.font(size: 9, weight: .regular, design: .monospaced))
                .foregroundStyle(PremiumDesignTokens.tertiary)
            }
        }
    }

    private var compactPlayer: some View {
        VStack(spacing: 7) {
            HStack(spacing: layout.layoutClass == .narrow ? 8 : 12) {
                metadataBlock(expanded: false)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .onTapGesture { model.send(.openExpanded(.media)) }

                transportControls(compact: true)
            }

            TimelineView(.periodic(from: .now, by: 0.5)) { context in
                NooksiProgress(
                    value: model.media.progress(at: context.date),
                    tint: artworkPalette.color
                )
            }
            .matchedGeometryEffect(id: "media.progress", in: namespace)
        }
        .padding(.horizontal, layout.layoutClass == .narrow ? 9 : 11)
        .padding(.vertical, 9)
        .nooksiGlassSurface(
            cornerRadius: 14,
            strength: model.settings.displaySettings.materialStrength
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .foregroundStyle(PremiumDesignTokens.text)
    }

    private func metadataBlock(expanded: Bool) -> some View {
        VStack(alignment: .leading, spacing: expanded ? 3 : 2) {
            if expanded {
                HStack(spacing: 7) {
                    sourcePill
                    if Date().timeIntervalSince(model.media.observedAt) > 15 {
                        Label("Wird aktualisiert", systemImage: "arrow.triangle.2.circlepath")
                            .font(NooksiTypography.content(size: 8, weight: .medium))
                            .foregroundStyle(.orange.opacity(0.78))
                    }
                }
            }

            Text(mediaTitle)
                .font(NooksiTypography.content(size: expanded ? 18 : 13, weight: .semibold))
                .lineLimit(expanded ? 2 : 1)
                .truncationMode(.tail)
                .layoutPriority(2)
                .contentTransition(.opacity)
                .animation(reduceMotion ? nil : NooksiMotion.content, value: model.media.playbackIdentifier)
                .matchedGeometryEffect(id: "media.title", in: namespace)

            if !mediaSubtitle.isEmpty {
                Text(mediaSubtitle)
                    .font(NooksiTypography.content(size: expanded ? 11 : 10))
                    .foregroundStyle(PremiumDesignTokens.tertiary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .contentTransition(.opacity)
                    .animation(reduceMotion ? nil : NooksiMotion.content, value: model.media.playbackIdentifier)
            }
        }
    }

    private func transportControls(compact: Bool) -> some View {
        GlassEffectContainer(spacing: compact ? NooksiControlTokens.compactControlSpacing : NooksiControlTokens.controlSpacing) {
            HStack(spacing: compact ? NooksiControlTokens.compactControlSpacing : NooksiControlTokens.controlSpacing) {
                mediaButton("backward.end.fill", .previous, prominent: false, compact: compact)
                mediaButton(model.media.isPlaying ? "pause.fill" : "play.fill", .playPause, prominent: true, compact: compact)
                mediaButton("forward.end.fill", .next, prominent: false, compact: compact)
            }
        }
        .matchedGeometryEffect(id: "media.controls", in: namespace)
    }

    @ViewBuilder private var outputPicker: some View {
        if model.settings.audio.showOutputPicker {
            Menu {
                ForEach(model.audioOutputDevices) { device in
                    Button {
                        model.selectAudioOutput(device.id)
                    } label: {
                        if device.id == model.systemAudio.deviceID {
                            Label(device.name, systemImage: "checkmark")
                        } else {
                            Text(device.name)
                        }
                    }
                }
            } label: {
                NooksiSymbol(
                    name: model.systemAudio.transport.symbol,
                    role: .tertiary,
                    compact: true
                )
                .nooksiGlassIconSurface(role: .tertiary, compact: true)
            }
            .menuStyle(.borderlessButton)
            .help(model.systemAudio.deviceName)
        }
    }

    private var sourcePill: some View {
        Menu {
            Button {
                model.selectMediaSource(.automatic)
            } label: {
                sourceMenuLabel("Automatisch", selected: model.mediaSourceSelection == .automatic)
            }
            Button {
                model.selectMediaSource(.spotify)
            } label: {
                sourceMenuLabel("Spotify", selected: model.mediaSourceSelection == .spotify)
            }
            Button {
                model.selectMediaSource(.browser)
            } label: {
                sourceMenuLabel("Browser", selected: model.mediaSourceSelection == .browser)
            }
        } label: {
            HStack(spacing: 4) {
                Text(model.media.source.isEmpty ? selectedSourceTitle : model.media.source)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .contentTransition(.opacity)
                    .animation(reduceMotion ? nil : NooksiMotion.content, value: model.media.playbackIdentifier)
                Image(systemName: "chevron.down")
                    .font(.system(size: 6, weight: .semibold))
            }
            .font(NooksiTypography.content(size: 9, weight: .medium))
            .foregroundStyle(PremiumDesignTokens.secondary)
            .padding(.horizontal, 7)
            .frame(height: 18)
            .background(Color.white.opacity(0.07), in: Capsule())
        }
        .menuStyle(.borderlessButton)
        .fixedSize(horizontal: false, vertical: true)
        .help("Wiedergabequelle auswählen")
    }

    private func sourceMenuLabel(_ title: String, selected: Bool) -> some View {
        HStack {
            Text(title)
            if selected { Image(systemName: "checkmark") }
        }
    }

    private var selectedSourceTitle: String {
        switch model.mediaSourceSelection {
        case .automatic: "Medien"
        case .spotify: "Spotify"
        case .browser: "Browser"
        }
    }

    private func mediaButton(
        _ icon: String,
        _ command: MediaCommand,
        prominent: Bool,
        compact: Bool = false
    ) -> some View {
        return Button { model.mediaCommand(command) } label: {
            NooksiSymbol(
                name: icon,
                role: prominent ? .primary : .secondary,
                compact: compact
            )
        }
        .buttonStyle(NooksiGlassIconButtonStyle(
            role: prominent ? .primary : .secondary,
            compact: compact
        ))
        .disabled(model.media.title.isEmpty || !model.media.capabilities.contains(command.capability))
        .accessibilityLabel(accessibilityTitle(for: command))
    }

    private func accessibilityTitle(for command: MediaCommand) -> String {
        switch command {
        case .playPause: model.media.isPlaying ? "Pause" : "Wiedergabe"
        case .previous: "Vorheriger Titel"
        case .next: "Nächster Titel"
        case .seek: "Wiedergabeposition"
        case .setVolume: "Medienlautstärke"
        }
    }

    private var mediaTitle: String {
        model.media.title.isEmpty ? String(localized: "no_media") : model.media.title
    }

    private var mediaSubtitle: String {
        [model.media.artist, model.media.source].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private var artworkRevision: String {
        let identity = model.media.artworkIdentifier
            ?? [model.media.title, model.media.artist].joined(separator: "\u{1F}")
        guard let data = model.media.artworkData else { return identity + "|pending" }
        let prefix = Data(data.prefix(12)).base64EncodedString()
        let suffix = Data(data.suffix(12)).base64EncodedString()
        return "\(identity)|\(data.count)|\(prefix)|\(suffix)"
    }

    private var displayedVolume: Double {
        model.media.capabilities.contains(.volume) ? (model.media.volume ?? 1) : model.systemVolume
    }

    private func setDisplayedVolume(_ value: Double) {
        if model.media.capabilities.contains(.volume) {
            model.setMediaVolume(value)
        } else {
            model.setSystemVolume(value)
        }
    }

    private func toggleDisplayedMute() {
        if model.media.capabilities.contains(.volume) {
            model.setMediaVolume(displayedVolume > 0.001 ? 0 : 0.6)
        } else {
            model.toggleSystemMute()
        }
    }

    private func displayedElapsed(at date: Date) -> Double {
        let elapsed = model.media.elapsed
            + (model.media.isPlaying ? max(0, date.timeIntervalSince(model.media.observedAt)) : 0)
        return min(max(elapsed, 0), max(model.media.duration, 0))
    }
}

private struct MediaVolumeControl: View {
    let value: Double
    let isMuted: Bool
    let tint: Color
    let setValue: (Double) -> Void
    let toggleMute: () -> Void
    @State private var draftValue: Double?

    private var displayedValue: Double {
        min(max(draftValue ?? value, 0), 1)
    }

    var body: some View {
        HStack(spacing: 5) {
            Button(action: toggleMute) {
                NooksiSymbol(
                    name: isMuted || displayedValue <= 0.001 ? "speaker.slash.fill" : "speaker.wave.2.fill",
                    role: .secondary,
                    compact: true
                )
            }
            .buttonStyle(NooksiGlassIconButtonStyle(role: .secondary, compact: true))
            .help(isMuted ? "Ton einschalten" : "Stummschalten")

            Slider(
                value: Binding(
                    get: { displayedValue },
                    set: { next in
                        draftValue = next
                        setValue(next)
                    }
                ),
                in: 0...1,
                onEditingChanged: { editing in
                    if !editing { draftValue = nil }
                }
            )
            .controlSize(.mini)
            .tint(tint)
            .frame(width: 62)
        }
        .accessibilityElement(children: .contain)
    }
}
