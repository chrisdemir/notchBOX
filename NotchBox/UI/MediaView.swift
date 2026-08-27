import AppKit
import SwiftUI

struct MediaView: View {
    @ObservedObject var model: AppModel
    let expanded: Bool
    let namespace: Namespace.ID
    @State private var seekValue: Double?
    @State private var artworkAccent = Color(red: 0.18, green: 0.16, blue: 0.24)

    var body: some View {
        Group {
            if expanded { expandedPlayer } else { compactPlayer }
        }
        .background(alignment: .leading) {
            if expanded {
                RadialGradient(
                    colors: [
                        artworkAccent.opacity(model.settings.displaySettings.gradientStrength * 4.4),
                        artworkAccent.opacity(model.settings.displaySettings.gradientStrength),
                        .clear
                    ],
                    center: .leading,
                    startRadius: 0,
                    endRadius: 330
                )
                .blur(radius: 22)
                .allowsHitTesting(false)
            }
        }
        .task(id: artworkRevision) {
            artworkAccent = averageArtworkColor(model.media.artworkData)
        }
    }

    private var expandedPlayer: some View {
        HStack(spacing: 14) {
            artwork
                .frame(width: expandedArtworkWidth, height: 126)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(Color.white.opacity(0.09), lineWidth: 0.75)
                }
                .shadow(
                    color: artworkAccent.opacity(model.settings.displaySettings.coverGlow),
                    radius: 18,
                    y: 8
                )
                .matchedGeometryEffect(id: "media.artwork", in: namespace)

            VerticalVolumeControl(
                value: displayedVolume,
                isMuted: model.media.capabilities.contains(.volume)
                    ? displayedVolume <= 0.001
                    : model.systemAudio.isMuted,
                setValue: setDisplayedVolume,
                toggleMute: toggleDisplayedMute
            )
            .frame(width: 22, height: 126)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    sourcePill
                    Spacer(minLength: 8)
                    outputPicker
                }

                Text(mediaTitle)
                    .font(.system(size: 20, weight: .semibold, design: .rounded))
                    .lineLimit(1)
                    .matchedGeometryEffect(id: "media.title", in: namespace)

                if !model.media.artist.isEmpty {
                    Text(model.media.artist)
                        .font(.system(size: 12, weight: .regular))
                        .foregroundStyle(.white.opacity(0.46))
                        .lineLimit(1)
                }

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
                        .tint(.white.opacity(0.82))
                        .disabled(!model.media.capabilities.contains(.seek) || model.media.duration <= 0)

                        HStack {
                            Text(timeString(seekValue ?? displayedElapsed(at: context.date)))
                            Spacer()
                            Text("−" + timeString(max(0, model.media.duration - (seekValue ?? displayedElapsed(at: context.date)))))
                        }
                        .font(.system(size: 9, weight: .regular, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.34))
                    }
                }
                .matchedGeometryEffect(id: "media.progress", in: namespace)

                HStack(spacing: 18) {
                    Spacer(minLength: 0)
                    mediaButton("backward.end.fill", .previous, prominent: false)
                    mediaButton(model.media.isPlaying ? "pause.fill" : "play.fill", .playPause, prominent: true)
                    mediaButton("forward.end.fill", .next, prominent: false)
                    Spacer(minLength: 0)
                }
                .matchedGeometryEffect(id: "media.controls", in: namespace)
            }
        }
        .foregroundStyle(.white)
    }

    @ViewBuilder private var outputPicker: some View {
        if model.settings.audio.showOutputPicker {
            Menu {
                ForEach(model.audioOutputDevices) { device in
                    Button {
                        model.selectAudioOutput(device.id)
                    } label: {
                        if device.id == model.systemAudio.deviceID { Label(device.name, systemImage: "checkmark") }
                        else { Text(device.name) }
                    }
                }
            } label: {
                Image(systemName: model.systemAudio.transport.symbol)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.white.opacity(0.38))
                    .frame(width: 22, height: 18)
            }
            .menuStyle(.borderlessButton)
            .help(model.systemAudio.deviceName)
        }
    }

    private var compactPlayer: some View {
        HStack(spacing: 10) {
            artwork
                .frame(width: 54, height: 54)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .matchedGeometryEffect(id: "media.artwork", in: namespace)
                .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .onTapGesture { model.send(.openExpanded(.media)) }

            VStack(alignment: .leading, spacing: 2) {
                Text(mediaTitle)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                    .matchedGeometryEffect(id: "media.title", in: namespace)
                    .contentShape(Rectangle())
                    .onTapGesture { model.send(.openExpanded(.media)) }
                Text(mediaSubtitle)
                    .font(.system(size: 9, weight: .regular))
                    .foregroundStyle(.white.opacity(0.4))
                    .lineLimit(1)
                TimelineView(.periodic(from: .now, by: 0.5)) { context in
                    ProgressView(value: model.media.progress(at: context.date))
                        .controlSize(.mini)
                        .tint(.white.opacity(0.68))
                }
                .matchedGeometryEffect(id: "media.progress", in: namespace)
                HStack(spacing: 13) {
                    mediaButton("backward.fill", .previous, prominent: false, compact: true)
                    mediaButton(model.media.isPlaying ? "pause.fill" : "play.fill", .playPause, prominent: false, compact: true)
                    mediaButton("forward.fill", .next, prominent: false, compact: true)
                }
                .matchedGeometryEffect(id: "media.controls", in: namespace)
            }
        }
        .foregroundStyle(.white)
    }

    private var sourcePill: some View {
        Text(model.media.source.isEmpty ? "Medien" : model.media.source)
            .font(.system(size: 9, weight: .medium))
            .foregroundStyle(.white.opacity(0.48))
            .lineLimit(1)
            .padding(.horizontal, 7)
            .frame(height: 17)
            .background(Color.white.opacity(0.065), in: Capsule())
    }

    @ViewBuilder private var artwork: some View {
        if let data = model.media.artworkData, let image = NSImage(data: data) {
            Image(nsImage: image)
                .resizable()
                .scaledToFill()
                .id(artworkRevision)
        } else {
            ZStack {
                LinearGradient(
                    colors: [Color(red: 0.2, green: 0.17, blue: 0.28), Color(red: 0.07, green: 0.07, blue: 0.09)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                Image(systemName: "waveform")
                    .font(.system(size: expanded ? 32 : 28, weight: .medium))
                    .foregroundStyle(.white.opacity(0.54))
            }
        }
    }

    private func mediaButton(
        _ icon: String,
        _ command: MediaCommand,
        prominent: Bool,
        compact: Bool = false
    ) -> some View {
        let size: CGFloat = compact ? 20 : (prominent ? 36 : 30)
        return Button { model.mediaCommand(command) } label: {
            Image(systemName: icon)
                .font(.system(size: compact ? 9 : (prominent ? 15 : 12), weight: .semibold))
                .foregroundStyle(prominent ? Color.black : Color.white.opacity(0.78))
                .frame(width: size, height: size)
                .background(prominent ? Color.white : Color.white.opacity(compact ? 0 : 0.065), in: Circle())
        }
        .buttonStyle(.plain)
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

    private var expandedArtworkWidth: CGFloat {
        guard let data = model.media.artworkData,
              let image = NSImage(data: data), image.size.height > 0 else { return 126 }
        return image.size.width / image.size.height > 1.25 ? 184 : 126
    }

    private func setDisplayedVolume(_ value: Double) {
        if model.media.capabilities.contains(.volume) { model.setMediaVolume(value) }
        else { model.setSystemVolume(value) }
    }

    private func toggleDisplayedMute() {
        if model.media.capabilities.contains(.volume) {
            model.setMediaVolume(displayedVolume > 0.001 ? 0 : 0.6)
        } else {
            model.toggleSystemMute()
        }
    }

    private func displayedElapsed(at date: Date) -> Double {
        let elapsed = model.media.elapsed + (model.media.isPlaying ? max(0, date.timeIntervalSince(model.media.observedAt)) : 0)
        return min(max(elapsed, 0), max(model.media.duration, 0))
    }

    private func timeString(_ seconds: Double) -> String {
        guard seconds.isFinite else { return "0:00" }
        let total = max(0, Int(seconds.rounded(.down)))
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    private func averageArtworkColor(_ data: Data?) -> Color {
        guard let data, let image = NSImage(data: data),
              let bitmap = NSBitmapImageRep(
                bitmapDataPlanes: nil,
                pixelsWide: 8,
                pixelsHigh: 8,
                bitsPerSample: 8,
                samplesPerPixel: 4,
                hasAlpha: true,
                isPlanar: false,
                colorSpaceName: .deviceRGB,
                bytesPerRow: 0,
                bitsPerPixel: 0
              ) else { return Color(red: 0.18, green: 0.16, blue: 0.24) }

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        image.draw(in: NSRect(x: 0, y: 0, width: 8, height: 8), from: .zero, operation: .copy, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()

        var red = 0.0, green = 0.0, blue = 0.0, samples = 0.0
        for x in 0..<8 {
            for y in 0..<8 {
                guard let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { continue }
                red += color.redComponent
                green += color.greenComponent
                blue += color.blueComponent
                samples += 1
            }
        }
        guard samples > 0 else { return Color(red: 0.18, green: 0.16, blue: 0.24) }
        return Color(red: red / samples, green: green / samples, blue: blue / samples)
    }
}

private struct VerticalVolumeControl: View {
    let value: Double
    let isMuted: Bool
    let setValue: (Double) -> Void
    let toggleMute: () -> Void
    @State private var draftValue: Double?
    @State private var lastSentAt = Date.distantPast

    private var displayedValue: Double {
        min(max(draftValue ?? value, 0), 1)
    }

    var body: some View {
        VStack(spacing: 6) {
            Button(action: toggleMute) {
                Image(systemName: isMuted || displayedValue <= 0.001 ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.white.opacity(0.72))
                    .frame(width: 22, height: 18)
            }
            .buttonStyle(.plain)
            .help(isMuted ? "Ton einschalten" : "Stummschalten")

            GeometryReader { proxy in
                ZStack(alignment: .bottom) {
                    Capsule().fill(.white.opacity(0.14))
                    Capsule()
                        .fill(.white.opacity(0.88))
                        .frame(height: max(3, proxy.size.height * displayedValue))
                    Circle()
                        .fill(.white)
                        .frame(width: 10, height: 10)
                        .shadow(color: .black.opacity(0.4), radius: 2, y: 1)
                        .offset(y: -max(0, (proxy.size.height - 10) * displayedValue))
                        .frame(maxHeight: .infinity, alignment: .bottom)
                }
                .frame(width: 4)
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { gesture in
                            updateVolume(for: gesture.location.y, height: proxy.size.height, final: false)
                        }
                        .onEnded { gesture in
                            updateVolume(for: gesture.location.y, height: proxy.size.height, final: true)
                        }
                )
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Lautstärke")
        .accessibilityValue(Text(displayedValue, format: .percent))
        .accessibilityAdjustableAction { direction in
            let delta = direction == .increment ? 0.05 : -0.05
            setValue(min(max(displayedValue + delta, 0), 1))
        }
    }

    private func updateVolume(for y: CGFloat, height: CGFloat, final: Bool) {
        guard height > 0 else { return }
        let next = min(max(1 - Double(y / height), 0), 1)
        draftValue = next
        let now = Date()
        if final || now.timeIntervalSince(lastSentAt) >= 0.08 {
            lastSentAt = now
            setValue(next)
        }
        if final { draftValue = nil }
    }
}
