import AppKit
import Testing
@testable import Nooksi

extension UserDefaults {
    /// Tests may run inside nooksi itself and must never see its real settings.
    /// Every caller gets its own store, because tests run in parallel.
    @MainActor static func temporary() -> UserDefaults {
        temporaryCount += 1
        let suite = "NooksiTests.temporary.\(temporaryCount)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

    @MainActor private static var temporaryCount = 0
}

/// Drives the real panel, tracker and model with a simulated pointer.
struct PointerTrackerTests {
    @MainActor private final class Rig {
        let model = AppModel(defaults: .temporary())
        let panel = NotchPanel()
        let tracker: PointerTracker
        var pointer = CGPoint(x: 720, y: 400)

        init(dwell: Double) {
            model.settings.hoverEnabled = true
            model.settings.hoverDelay = dwell
            model.updateDisplay(hasPhysicalNotch: false, notchSize: .init(width: 320, height: 30), screenSize: .init(width: 1_440, height: 900), scale: 2)
            tracker = PointerTracker(panel: panel)
            tracker.pointerLocation = { [unowned self] in pointer }
            tracker.region = { [unowned self] in
                PointerRegion(topCenter: .init(x: 720, y: 900), size: model.geometry.size, shoulderWidth: 12, controlsWidth: model.idleControlsWidth)
            }
            tracker.controlsChanged = { [unowned self] in model.setPointerOnControls($0) }
            tracker.insideChanged = { [unowned self] in model.send(.hoverChanged($0)) }
        }

        func move(_ x: CGFloat, _ y: CGFloat) { pointer = .init(x: x, y: y); tracker.synchronize() }
        /// Waits for a state instead of a fixed time, so a busy Mac cannot fail the test.
        func waits(for condition: () -> Bool) async throws -> Bool {
            for _ in 0..<200 where !condition() { try await Task.sleep(for: .milliseconds(25)) }
            return condition()
        }
        var isOpen: Bool { if case .expanded = model.state { true } else { false } }
    }

    @Test @MainActor func clicksBesideTheIslandReachTheAppsBelow() {
        let rig = Rig(dwell: 5)
        rig.move(720, 890); #expect(!rig.panel.ignoresMouseEvents)
        for point in [(720.0, 780.0), (440.0, 890.0), (1_000.0, 890.0)] {
            rig.move(point.0, point.1)
            #expect(rig.panel.ignoresMouseEvents, "\(point)")
        }
    }

    @Test @MainActor func stayingOpensAndLeavingCloses() async throws {
        let rig = Rig(dwell: 0.2)
        rig.move(720, 890)
        #expect(!rig.isOpen)
        #expect(try await rig.waits(for: { rig.isOpen }))
        // The larger island keeps the pointer inside while moving down in it.
        rig.move(720, 800)
        try await Task.sleep(for: .milliseconds(500))
        #expect(rig.isOpen && !rig.panel.ignoresMouseEvents)
        rig.move(720, 300)
        #expect(try await rig.waits(for: { rig.model.state == .idle }))
        #expect(rig.panel.ignoresMouseEvents)
    }

    @Test @MainActor func restingOnThePlaybackButtonsNeverOpens() async throws {
        let rig = Rig(dwell: 0.2)
        rig.model.receiveMediaSnapshot(MediaSnapshot(
            title: "Titel", artist: "Kanal", source: "Safari", duration: 100, elapsed: 1, isPlaying: true,
            artworkData: nil, artworkIdentifier: "x", capabilities: [.playPause, .next]
        ))
        #expect(rig.model.idleControlsWidth > 60)
        for x in [870.0, 850, 815, 866] {
            rig.move(x, 890)
            try await Task.sleep(for: .milliseconds(350))
            #expect(!rig.isOpen, "\(x)")
        }
        // Moving further in, onto the title, opens as usual.
        rig.move(700, 890)
        #expect(try await rig.waits(for: { rig.isOpen }))
    }

    @Test @MainActor func brushingPastDoesNotOpen() async throws {
        let rig = Rig(dwell: 1.2)
        for _ in 0..<5 {
            rig.move(720, 890); try await Task.sleep(for: .milliseconds(60)); rig.move(720, 500)
            try await Task.sleep(for: .milliseconds(60))
            #expect(!rig.isOpen)
        }
        try await Task.sleep(for: .milliseconds(1_400))
        #expect(rig.model.state == .idle)
    }
}
