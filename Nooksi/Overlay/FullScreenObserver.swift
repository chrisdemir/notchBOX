import AppKit
import Combine

/// What the window list tells about one window; never its title or content.
struct ScreenWindow: Equatable {
    let layer: Int
    /// In the coordinates of the window list: the origin is at the top left.
    let bounds: CGRect
    var isFrontmostApp = false

    /// - Parameters:
    ///   - screen: in the same coordinates as the windows.
    ///   - housingHeight: height of a real camera housing, otherwise 0.
    static func isFullScreen(_ windows: [ScreenWindow], screen: CGRect, housingHeight: CGFloat) -> Bool {
        let hasMenuBar = windows.contains {
            $0.layer == Int(CGWindowLevelForKey(.mainMenuWindow)) && $0.bounds.intersects(screen)
        }
        // Beside a housing, full-screen windows usually start below it. There
        // only the missing menu bar tells them from a zoomed window.
        let top = screen.minY + (hasMenuBar ? 0 : housingHeight)
        return windows.contains { window in
            (window.layer == 0 || window.isFrontmostApp && window.layer > 0)
                && window.bounds.minX <= screen.minX + 1 && window.bounds.maxX >= screen.maxX - 1
                && window.bounds.minY <= top + 1 && window.bounds.maxY >= screen.maxY - 1
        }
    }
}

/// Watches whether a window fills the screen of the island, e.g. a video.
@MainActor
final class FullScreenObserver {
    var screen: (() -> NSScreen?)?
    var changed: (() -> Void)?
    private(set) var isFullScreen = false

    private var timer: Timer?
    private var pending: Task<Void, Never>?
    private var cancellables: Set<AnyCancellable> = []

    func start() {
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didActivateApplicationNotification] {
            center.publisher(for: name).receive(on: DispatchQueue.main)
                .sink { [weak self] _ in MainActor.assumeIsolated { self?.updateDuringTransition() } }.store(in: &cancellables)
        }
        // Some players only enlarge their window, which nothing announces.
        let timer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.update() }
        }
        timer.tolerance = 0.5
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

    /// The window reaches its final size only at the end of the animation.
    private func updateDuringTransition() {
        update()
        pending?.cancel()
        pending = Task { [weak self] in
            for _ in 0..<4 {
                try? await Task.sleep(for: .milliseconds(250))
                guard !Task.isCancelled else { return }
                self?.update()
            }
        }
    }

    func update() {
        guard let screen = screen?(), let primary = NSScreen.screens.first, let windows = Self.windows() else { return }
        let frame = CGRect(
            x: screen.frame.minX, y: primary.frame.maxY - screen.frame.maxY,
            width: screen.frame.width, height: screen.frame.height
        )
        let result = ScreenWindow.isFullScreen(windows, screen: frame, housingHeight: screen.safeAreaInsets.top)
        guard result != isFullScreen else { return }
        isFullScreen = result
        changed?()
    }

    /// Reads positions only, which needs no permission.
    private static func windows() -> [ScreenWindow]? {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else { return nil }
        let frontmost = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let own = ProcessInfo.processInfo.processIdentifier
        return list.compactMap { window in
            guard let layer = window[kCGWindowLayer as String] as? Int, layer >= 0,
                  let owner = window[kCGWindowOwnerPID as String] as? pid_t, owner != own,
                  (window[kCGWindowAlpha as String] as? Double ?? 1) > 0,
                  let dictionary = window[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: dictionary) else { return nil }
            return .init(layer: layer, bounds: bounds, isFrontmostApp: owner == frontmost)
        }
    }
}
