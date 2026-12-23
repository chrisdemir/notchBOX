import AppKit
import Testing
@testable import Nooksi

/// Drives the real panel, tracker and model with a simulated pointer.
struct PointerTrackerTests {
    @MainActor private final class Rig {
        let model = AppModel()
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
                PointerRegion(topCenter: .init(x: 720, y: 900), size: model.geometry.size, shoulderWidth: 12)
            }
            tracker.insideChanged = { [unowned self] in model.send(.hoverChanged($0)) }
        }

        func move(_ x: CGFloat, _ y: CGFloat) { pointer = .init(x: x, y: y); tracker.synchronize() }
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
        try await Task.sleep(for: .milliseconds(600))
        #expect(rig.isOpen)
        // The larger island keeps the pointer inside while moving down in it.
        rig.move(720, 800)
        try await Task.sleep(for: .milliseconds(500))
        #expect(rig.isOpen && !rig.panel.ignoresMouseEvents)
        rig.move(720, 300)
        try await Task.sleep(for: .milliseconds(700))
        #expect(rig.model.state == .idle && rig.panel.ignoresMouseEvents)
    }

    @Test @MainActor func brushingPastDoesNotOpen() async throws {
        let rig = Rig(dwell: 0.4)
        for _ in 0..<5 {
            rig.move(720, 890); try await Task.sleep(for: .milliseconds(60)); rig.move(720, 500)
            try await Task.sleep(for: .milliseconds(60))
            #expect(!rig.isOpen)
        }
        try await Task.sleep(for: .milliseconds(700))
        #expect(rig.model.state == .idle)
    }
}
