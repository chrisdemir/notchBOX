import AppKit
import ApplicationServices
import Combine

/// Finds out how far the menus of the active app reach into the menu bar.
/// macOS lets nobody move them, so the island has to make room instead. This
/// needs the Accessibility permission; only the menus' positions are read.
@MainActor
final class AppMenuObserver {
    /// Distance from the left screen edge to the end of the last menu.
    private(set) var menusEnd: CGFloat = 0
    private(set) var isTrusted = false
    var isEnabled: (() -> Bool)?
    var changed: (() -> Void)?

    private var timer: Timer?
    private var pending: Task<Void, Never>?
    private var cancellables: Set<AnyCancellable> = []

    func start() {
        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didActivateApplicationNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.update(repeating: true) } }.store(in: &cancellables)
        // Menus also come and go while an app stays in front, and so does the permission.
        let timer = Timer(timeInterval: 3, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { if self?.pending == nil { self?.update() } }
        }
        timer.tolerance = 1
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        update()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        pending?.cancel()
        cancellables.removeAll()
    }

    /// - Parameter repeating: an app that just came to the front may still be building its menus.
    func update(repeating: Bool = false) {
        pending?.cancel()
        pending = nil
        guard isEnabled?() == true else { set(end: 0, trusted: isTrusted); return }
        guard AXIsProcessTrusted() else { set(end: 0, trusted: false); return }
        set(end: menusEnd, trusted: true)
        guard let app = NSWorkspace.shared.menuBarOwningApplication, let primary = NSScreen.screens.first else { return }
        let pid = app.processIdentifier
        let screens = NSScreen.screens.map {
            CGRect(x: $0.frame.minX, y: primary.frame.maxY - $0.frame.maxY, width: $0.frame.width, height: $0.frame.height)
        }
        pending = Task { [weak self] in
            for delay in repeating ? [0, 300, 900] : [0] {
                if delay > 0 { try? await Task.sleep(for: .milliseconds(delay)) }
                // Off the main thread, because a busy app answers late.
                let frames = await Task.detached { Self.menuFrames(of: pid) }.value
                guard !Task.isCancelled, let self else { return }
                if let end = Self.end(of: frames, screens: screens) { self.set(end: end, trusted: true) }
            }
            self?.pending = nil
        }
    }

    private func set(end: CGFloat, trusted: Bool) {
        guard end != menusEnd || trusted != isTrusted else { return }
        menusEnd = end
        isTrusted = trusted
        changed?()
    }

    /// Nil if the app gave no usable answer; then the last value stays.
    nonisolated static func end(of frames: [CGRect], screens: [CGRect]) -> CGFloat? {
        let visible = frames.filter { $0.width > 0 && $0.height > 0 }
        guard let last = visible.max(by: { $0.maxX < $1.maxX }),
              let screen = screens.first(where: { $0.contains(CGPoint(x: last.minX, y: last.midY)) }) else { return nil }
        return last.maxX - screen.minX
    }

    private nonisolated static func menuFrames(of pid: pid_t) -> [CGRect] {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.5)
        guard let bar = value(kAXMenuBarAttribute, of: app), CFGetTypeID(bar) == AXUIElementGetTypeID() else { return [] }
        let menuBar = bar as! AXUIElement
        AXUIElementSetMessagingTimeout(menuBar, 0.5)
        guard let menus = value(kAXChildrenAttribute, of: menuBar) as? [AXUIElement] else { return [] }
        // The last ones decide; the rest only matters if they have no size.
        return menus.suffix(3).compactMap { menu in
            AXUIElementSetMessagingTimeout(menu, 0.5)
            var origin = CGPoint.zero, size = CGSize.zero
            guard let position = value(kAXPositionAttribute, of: menu), CFGetTypeID(position) == AXValueGetTypeID(),
                  let extent = value(kAXSizeAttribute, of: menu), CFGetTypeID(extent) == AXValueGetTypeID(),
                  AXValueGetValue(position as! AXValue, .cgPoint, &origin),
                  AXValueGetValue(extent as! AXValue, .cgSize, &size) else { return nil }
            return CGRect(origin: origin, size: size)
        }
    }

    private nonisolated static func value(_ attribute: String, of element: AXUIElement) -> CFTypeRef? {
        var result: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, attribute as CFString, &result) == .success ? result : nil
    }
}
