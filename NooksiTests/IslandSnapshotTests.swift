import AppKit
import SwiftUI
import Testing
@testable import Nooksi

/// Renders every island state with the real views. Set NOOKSI_DESIGN_SNAPSHOT
/// to a file path to also write the images next to it.
struct IslandSnapshotTests {
    @Test @MainActor func everyStateRendersInsideTheShape() async throws {
        let model = AppModel(defaults: .temporary())
        model.settings.hoverEnabled = true
        model.settings.hoverDelay = 1.2
        model.updateDisplay(hasPhysicalNotch: false, notchSize: .init(width: 320, height: 30), screenSize: .init(width: 1_440, height: 900), scale: 2)
        let song = MediaSnapshot(
            title: "Night Drive – Extended Live Session in Berlin", artist: "Aurora Lane", source: "Safari",
            duration: 247, elapsed: 83, isPlaying: true, artworkData: try cover(wide: false), artworkIdentifier: "square",
            capabilities: [.playPause, .previous, .next, .seek]
        )
        var video = song
        video.title = "So baust du eine Insel"; video.artworkData = try cover(wide: true); video.artworkIdentifier = "wide"; video.isPlaying = false

        try await render(model, "idle-clock")
        model.send(.openExpanded(.media)); try await render(model, "open-starter")
        model.send(.dismiss)
        model.receiveMediaSnapshot(song)
        try await render(model, "idle-media")
        model.send(.hoverChanged(true)); try await render(model, "idle-touched")
        model.send(.openExpanded(.media)); try await render(model, "open-media")
        model.receiveMediaSnapshot(video); try await render(model, "open-video-paused")
        for module in [NotchModule.shelf, .screenshots, .agenda] {
            model.send(.openExpanded(module)); try await render(model, "open-\(module.rawValue)")
        }
        let files = ["/System/Library/CoreServices/Finder.app", "/etc/hosts", "/Library/User Pictures"].map(URL.init(fileURLWithPath:))
        model.shelf.add(urls: files, policy: .session)
        model.send(.openExpanded(.shelf)); try await render(model, "open-shelf-files")
        model.send(.filesDropped(3)); try await render(model, "glance-drop")
    }

    @MainActor private func render(_ model: AppModel, _ name: String) async throws {
        let size = NSSize(width: 700, height: 440)
        let host = NSHostingView(rootView: NotchRootView(model: model)
            .frame(width: size.width, height: size.height)
            .background(LinearGradient(colors: [.init(red: 0.45, green: 0.62, blue: 0.80), .init(red: 0.82, green: 0.70, blue: 0.62)], startPoint: .top, endPoint: .bottom)))
        let window = NSWindow(contentRect: .init(origin: .zero, size: size), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        // Artwork is resolved in a task after the first layout.
        try await Task.sleep(for: .milliseconds(500))
        host.layoutSubtreeIfNeeded()
        let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        // The centre of the top edge always belongs to the black island.
        let top = try #require(bitmap.colorAt(x: bitmap.pixelsWide / 2, y: 2)?.usingColorSpace(.deviceRGB))
        #expect(top.redComponent < 0.35 && top.blueComponent < 0.35, "\(name)")
        if let path = ProcessInfo.processInfo.environment["NOOKSI_DESIGN_SNAPSHOT"] {
            let url = URL(fileURLWithPath: path).deletingLastPathComponent().appendingPathComponent("island-\(name).png")
            try #require(bitmap.representation(using: .png, properties: [:])).write(to: url)
        }
        window.close()
    }

    @MainActor private func cover(wide: Bool) throws -> Data {
        let size = NSSize(width: wide ? 480 : 300, height: wide ? 270 : 300)
        let image = NSImage(size: size, flipped: false) { rect in
            NSGradient(colors: [.systemOrange, .systemPink, .systemIndigo])?.draw(in: rect, angle: 60)
            NSColor.white.withAlphaComponent(0.85).setFill()
            NSBezierPath(ovalIn: rect.insetBy(dx: rect.width * 0.36, dy: rect.height * 0.30)).fill()
            return true
        }
        let tiff = try #require(image.tiffRepresentation)
        return try #require(NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]))
    }
}
