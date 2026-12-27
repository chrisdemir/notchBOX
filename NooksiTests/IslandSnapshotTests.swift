import AppKit
import SwiftUI
import Testing
@testable import Nooksi

/// Renders every island state with the real views. Set NOOKSI_DESIGN_SNAPSHOT
/// to a file path to also write the images next to it.
struct IslandSnapshotTests {
    @Test(arguments: [ArtificialShape.notch, .island]) @MainActor
    func everyStateRendersInsideTheShape(shape: ArtificialShape) async throws {
        let defaults = UserDefaults.temporary()
        let weather = WeatherSnapshot(temperature: 7.6, code: 2, isDay: true, fetchedAt: Date())
        defaults.set(try JSONEncoder().encode(weather), forKey: "weather.current")
        let reader = EventReader(events: Self.events(count: 3))
        let calendar = CalendarService(defaults: defaults, reader: reader, accessProvider: { .available })
        await calendar.refresh()?.value
        // A pasteboard of its own keeps the real clipboard out of the test.
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let model = AppModel(defaults: defaults, calendar: calendar, clipboard: ClipboardStore(defaults: defaults, pasteboard: pasteboard))
        defer { model.settings.clipboardHistoryEnabled = false; model.clipboard.stop() }
        model.weather.restoreCache()
        model.settings.hoverEnabled = true
        model.settings.hoverDelay = 1.2
        model.settings.displaySettings.artificialShape = shape
        model.updateDisplay(hasPhysicalNotch: false, notchSize: .init(width: 320, height: 30), screenSize: .init(width: 1_440, height: 900), scale: 2)
        let song = MediaSnapshot(
            title: "Night Drive – Extended Live Session in Berlin", artist: "Aurora Lane", source: "Safari",
            duration: 247, elapsed: 83, isPlaying: true, artworkData: try cover([.systemOrange, .systemPink, .systemIndigo]), artworkIdentifier: "square",
            capabilities: [.playPause, .previous, .next, .seek]
        )
        var video = song
        video.title = "So baust du eine Insel"; video.artworkData = try cover([.systemTeal, .systemGreen], wide: true); video.artworkIdentifier = "wide"; video.isPlaying = false
        var bright = song
        bright.title = "Weiß"; bright.artworkData = try cover([.white, .systemYellow]); bright.artworkIdentifier = "bright"
        var dark = song
        dark.title = "Mitternacht"; dark.artworkData = try cover([.black, .darkGray]); dark.artworkIdentifier = "dark"

        let prefix = "\(shape)-"
        try await render(model, prefix + "idle-clock")
        model.send(.openExpanded(.media)); try await render(model, prefix + "open-starter")
        model.send(.dismiss)
        model.receiveMediaSnapshot(song)
        try await render(model, prefix + "idle-media")
        model.send(.hoverChanged(true)); try await render(model, prefix + "idle-touched")
        model.send(.openExpanded(.media)); try await render(model, prefix + "open-media")
        model.send(.openExpanded(.agenda)); try await render(model, prefix + "open-agenda")
        if shape == .notch {
            model.settings.agenda.range = .month; try await render(model, prefix + "open-month")
            model.settings.agenda.range = .week
            model.send(.openExpanded(.media))
            for (name, media) in [("video-paused", video), ("bright", bright), ("dark", dark)] {
                model.receiveMediaSnapshot(media); try await render(model, prefix + name)
            }
            model.send(.openExpanded(.screenshots)); try await render(model, prefix + "open-screenshots")
            model.send(.openExpanded(.shelf)); try await render(model, prefix + "open-shelf")
            let files = ["/System/Library/CoreServices/Finder.app", "/etc/hosts", "/Library/User Pictures"].map(URL.init(fileURLWithPath:))
            model.shelf.add(urls: files, policy: .session)
            try await render(model, prefix + "open-shelf-files")
            model.send(.dragChanged(true)); try await render(model, prefix + "open-shelf-drag")
            model.send(.dragChanged(false))
            for text in ["Treffpunkt 18:30 Uhr am Bahnhof, Gleis 4. Bitte pünktlich sein.", "https://developer.apple.com/design", "let island = Notch()"] {
                model.clipboard.addText(text)
            }
            model.settings.clipboardHistoryEnabled = true
            model.send(.openExpanded(.shelf))
            model.showsClipboard = true; try await render(model, prefix + "open-clipboard")
            model.showsClipboard = false
            model.send(.filesDropped(3)); try await render(model, prefix + "glance-drop")
        }
    }

    /// The closed island beside a housing, which is drawn in grey here because
    /// a real one is part of the display and never in an image.
    @Test @MainActor func housingStatesNeverReachBelowTheHousing() async throws {
        let model = try await Self.model()
        let housing = CGSize(width: 185, height: 32)
        model.updateDisplay(hasPhysicalNotch: true, notchSize: housing, screenSize: .init(width: 1_512, height: 982), scale: 2)
        var song = MediaSnapshot(
            title: "Night Drive", artist: "Aurora Lane", source: "Safari", duration: 247, elapsed: 83, isPlaying: true,
            artworkData: try cover([.systemOrange, .systemPink, .systemIndigo]), artworkIdentifier: "square",
            capabilities: [.playPause, .previous, .next, .seek]
        )
        try await render(model, "housing-empty", housing: housing)
        model.receiveMediaSnapshot(song)
        try await render(model, "housing-default", housing: housing)
        let choices: [(String, NotchAccessories)] = [
            ("swapped", .init(leading: .playPause, trailing: .waveform)), ("cover-next", .init(leading: .cover, trailing: .next)),
            ("agenda-weather", .init(leading: .agenda, trailing: .weather)), ("one-side", .init(leading: .none, trailing: .playPause))
        ]
        for (name, sides) in choices {
            model.settings.displaySettings.notchAccessories = sides
            model.updateNotchAccessories()
            #expect(model.notchAccessories == sides)
            try await render(model, "housing-\(name)", housing: housing)
        }
        song.isPlaying = false; model.receiveMediaSnapshot(song)
        model.settings.displaySettings.notchAccessories = .init(leading: .waveform, trailing: .playPause)
        model.updateNotchAccessories()
        try await render(model, "housing-paused", housing: housing)
        model.send(.openExpanded(.media)); try await render(model, "housing-open-media", housing: housing)
        model.send(.openExpanded(.agenda)); try await render(model, "housing-open-agenda", housing: housing)
        model.send(.dismiss)
        model.send(.filesDropped(3)); try await render(model, "housing-glance", housing: housing)
    }

    /// During a film the closed island is one black surface of unchanged size.
    @Test @MainActor func fullScreenLeavesTheIslandBlack() async throws {
        let model = try await Self.model()
        model.updateDisplay(hasPhysicalNotch: false, notchSize: .init(width: 320, height: 30), screenSize: .init(width: 1_440, height: 900), scale: 2)
        model.receiveMediaSnapshot(MediaSnapshot(
            title: "Night Drive", artist: "Aurora Lane", source: "Safari", duration: 247, elapsed: 83, isPlaying: true,
            artworkData: try cover([.systemOrange, .systemPink, .systemIndigo]), artworkIdentifier: "square", capabilities: [.playPause]
        ))
        model.updateMenus(end: 690, isTrusted: true)
        try await render(model, "menus")
        model.updateMenus(end: 0, isTrusted: true)
        let size = model.geometry.size
        for name in ["fullscreen", "fullscreen-left"] {
            model.setFullScreen(name == "fullscreen")
            let bitmap = try await render(model, name)
            #expect(model.geometry.size == size)
            let scale = CGFloat(bitmap.pixelsWide) / 700
            var brightest: CGFloat = 0
            for x in stride(from: (350 - 130) * scale, to: (350 + 130) * scale, by: 2) {
                for y in stride(from: 4 * scale, to: 26 * scale, by: 2) {
                    let color = try #require(bitmap.colorAt(x: Int(x), y: Int(y))?.usingColorSpace(.deviceRGB))
                    brightest = max(brightest, color.redComponent)
                }
            }
            #expect(name == "fullscreen" ? brightest < 0.02 : brightest > 0.5, "\(name) \(brightest)")
        }
    }

    /// Capture and timer beside the menu, also where a housing leaves little room.
    @Test @MainActor func quickActionsAndTimersRender() async throws {
        let model = try await Self.model()
        let screen = CGSize(width: 1_440, height: 900)
        model.updateDisplay(hasPhysicalNotch: false, notchSize: .init(width: 320, height: 30), screenSize: screen, scale: 2)
        let id = try #require(model.startTimer(minutes: 25))
        try await render(model, "timer-idle")
        model.toggleTimer(id); try await render(model, "timer-idle-paused"); model.toggleTimer(id)
        model.send(.openExpanded(.media)); try await render(model, "timer-open")
        let capture = FileManager.default.temporaryDirectory.appendingPathComponent("nooksi-\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at: capture) }
        try cover([.systemTeal, .systemGreen], wide: true).write(to: capture)
        model.presentCapture(capture); try await render(model, "capture")

        let housing = CGSize(width: 185, height: 32)
        model.settings.displaySettings.expandedWidth = 520
        model.settings.displaySettings.expandedScale = 0.75
        model.updateDisplay(hasPhysicalNotch: true, notchSize: housing, screenSize: screen, scale: 2)
        model.send(.openExpanded(.shelf)); model.send(.pinToggled)
        try await render(model, "timer-narrow-housing", housing: housing)
        model.cancelTimer(id); try await render(model, "narrow-housing", housing: housing)
        model.send(.dismiss); model.startTimer(minutes: 90)
        try await render(model, "timer-idle-housing", housing: housing)
    }

    @Test(arguments: SettingsSection.allCases) @MainActor
    func settingsPagesRender(section: SettingsSection) async throws {
        let model = try await Self.model()
        model.updateDisplay(hasPhysicalNotch: false, notchSize: .init(width: 320, height: 30), screenSize: .init(width: 1_440, height: 900), scale: 2)
        // Shows the hint about the missing permission as well.
        model.settings.islandAvoidsMenus = true
        if section == .island || section == .audio {
            model.receiveMediaSnapshot(MediaSnapshot(
                title: "Night Drive", artist: "Aurora Lane", source: "Safari", duration: 247, elapsed: 83, isPlaying: true,
                artworkData: try cover([.systemOrange, .systemPink, .systemIndigo]), artworkIdentifier: "square", capabilities: [.playPause]
            ))
        }
        let size = NSSize(width: 900, height: section == .island ? 1_080 : 660)
        try await write(SettingsView(model: model, section: section), size: size, name: "settings-\(section.rawValue)")
        if section == .island {
            model.settings.displaySettings.notchMode = .physical
            model.updateDisplay(hasPhysicalNotch: true, notchSize: .init(width: 185, height: 32), screenSize: .init(width: 1_440, height: 900), scale: 2)
            try await write(SettingsView(model: model, section: section), size: size, name: "settings-island-housing")
        }
    }

    @MainActor private static func model() async throws -> AppModel {
        let defaults = UserDefaults.temporary()
        defaults.set(try JSONEncoder().encode(WeatherSnapshot(temperature: 7.6, code: 2, isDay: true, fetchedAt: Date())), forKey: "weather.current")
        let calendar = CalendarService(defaults: defaults, reader: EventReader(events: events(count: 3)), accessProvider: { .available })
        await calendar.refresh()?.value
        let model = AppModel(defaults: defaults, calendar: calendar, clipboard: ClipboardStore(defaults: defaults, pasteboard: .withUniqueName()))
        model.weather.restoreCache()
        return model
    }

    private struct EventReader: CalendarReading {
        let events: [CalendarEventSnapshot]
        func read(from: Date, to: Date, selected: [String]?) async throws -> ([AgendaCalendar], [CalendarEventSnapshot]) {
            ([.init(id: "a", title: "Privat", color: [0.2, 0.6, 1])], events)
        }
    }

    private static func events(count: Int) -> [CalendarEventSnapshot] {
        let colors: [[Double]] = [[0.25, 0.62, 1], [1, 0.62, 0.2], [0.5, 0.85, 0.4]]
        let titles = ["Design Review", "Zahnarzt", "Abendessen mit Freunden"]
        return (0..<count).map { index in
            let start = Date().addingTimeInterval(Double(index) * 2_400 + 600)
            return .init(id: "\(index)", calendarID: "a", calendarName: "Privat", color: colors[index % 3], title: titles[index % 3],
                         start: start, end: start.addingTimeInterval(1_800), isAllDay: false,
                         meetingURL: index == 0 ? URL(string: "https://meet.google.com/abc") : nil)
        }
    }

    @discardableResult
    @MainActor private func render(_ model: AppModel, _ name: String, housing: CGSize? = nil) async throws -> NSBitmapImageRep {
        let size = NSSize(width: 700, height: 440)
        let bitmap = try await write(NotchRootView(model: model)
            .frame(width: size.width, height: size.height)
            .background(LinearGradient(colors: [.init(red: 0.45, green: 0.62, blue: 0.80), .init(red: 0.82, green: 0.70, blue: 0.62)], startPoint: .top, endPoint: .bottom))
            .overlay(alignment: .top) {
                if let housing {
                    UnevenRoundedRectangle(bottomLeadingRadius: 9, bottomTrailingRadius: 9, style: .continuous)
                        .fill(Color(white: 0.16)).frame(width: housing.width, height: housing.height)
                }
            }, size: size, name: "island-\(name)")
        // The centre of the top edge always belongs to the black island.
        let top = try #require(bitmap.colorAt(x: bitmap.pixelsWide / 2, y: 10)?.usingColorSpace(.deviceRGB))
        #expect(top.redComponent < 0.35 && top.blueComponent < 0.35, "\(name)")
        if let housing, model.state == .idle {
            // One point below the housing the wallpaper shows across the whole width.
            let scale = CGFloat(bitmap.pixelsHigh) / size.height
            for x in stride(from: 0, to: bitmap.pixelsWide, by: 8) {
                let color = try #require(bitmap.colorAt(x: x, y: Int((housing.height + 1.5) * scale))?.usingColorSpace(.deviceRGB))
                #expect(color.redComponent > 0.4, "\(name) at \(x)")
            }
        }
        return bitmap
    }

    /// Draws into an image. The window is never put on the screen.
    @discardableResult
    @MainActor private func write(_ view: some View, size: NSSize, name: String) async throws -> NSBitmapImageRep {
        let host = NSHostingView(rootView: view)
        let window = NSWindow(contentRect: .init(origin: .zero, size: size), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        // Artwork is resolved in a task after the first layout.
        try await Task.sleep(for: .milliseconds(name.hasPrefix("settings") ? 1_500 : 500))
        host.layoutSubtreeIfNeeded()
        let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        if let path = ProcessInfo.processInfo.environment["NOOKSI_DESIGN_SNAPSHOT"] {
            let url = URL(fileURLWithPath: path).deletingLastPathComponent().appendingPathComponent("\(name).png")
            try #require(bitmap.representation(using: .png, properties: [:])).write(to: url)
        }
        window.close()
        return bitmap
    }

    @MainActor private func cover(_ colors: [NSColor], wide: Bool = false) throws -> Data {
        let size = NSSize(width: wide ? 480 : 300, height: wide ? 270 : 300)
        let image = NSImage(size: size, flipped: false) { rect in
            NSGradient(colors: colors)?.draw(in: rect, angle: 60)
            NSColor.white.withAlphaComponent(0.85).setFill()
            let side = rect.height * 0.36
            NSBezierPath(ovalIn: NSRect(x: rect.midX - side / 2, y: rect.midY - side / 2, width: side, height: side)).fill()
            return true
        }
        let tiff = try #require(image.tiffRepresentation)
        return try #require(NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]))
    }
}
