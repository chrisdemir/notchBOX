import AppKit
import Combine

/// Decides where the menu-bar items have to part so that none of them touches
/// the island.
struct MenuBarGap: Equatable {
    /// Right edge of the empty space: the left edge of the first item that fits
    /// completely between the island and the screen edge.
    let trailing: CGFloat
    let width: CGFloat
    /// False if every given item fits beside the island anyway.
    let isNeeded: Bool

    /// - Parameter widths: item widths from right to left, without the spacer.
    static func resolve(widths: [CGFloat], screenMaxX: CGFloat, island: ClosedRange<CGFloat>) -> MenuBarGap {
        var edge = screenMaxX
        var total = screenMaxX
        for width in widths {
            total -= width
            if edge == total + width, total >= island.upperBound { edge = total }
        }
        return .init(trailing: edge, width: edge - island.lowerBound, isNeeded: total < island.upperBound)
    }
}

/// macOS keeps menu-bar items clear of a real camera housing only. For the
/// artificial island an empty status item does the same: it is as wide as the
/// island and sits exactly behind it, so further items continue to its left.
/// macOS hides those that no longer fit. Items of other apps are never changed.
@MainActor
final class MenuBarSpacer {
    private static let positionKey = "menuBarSpacer.position"
    private static let maximumAttempts = 8

    /// Screen and horizontal extent of the island, or nil if nothing must move.
    var island: (() -> (screen: NSScreen, extent: ClosedRange<CGFloat>)?)?

    private var item: NSStatusItem?
    private var generation = 0
    private var position: Double?
    private var attempts = 0
    private var failedLayout: [CGFloat]?
    private var timer: Timer?
    private var pending: Task<Void, Never>?
    private var cancellables: Set<AnyCancellable> = []

    func start() {
        position = UserDefaults.standard.object(forKey: Self.positionKey) as? Double
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification, NSWorkspace.didWakeNotification] {
            center.publisher(for: name).receive(on: DispatchQueue.main)
                .sink { [weak self] _ in MainActor.assumeIsolated { self?.update(after: 1) } }.store(in: &cancellables)
        }
        // Item widths also change without any notification, e.g. the battery.
        let timer = Timer(timeInterval: 10, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.update() }
        }
        timer.tolerance = 5
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        update(after: 1)
    }

    /// Leaves the item to the end of the process: removing it would also make
    /// macOS forget its position.
    func stop() {
        timer?.invalidate()
        timer = nil
        pending?.cancel()
        cancellables.removeAll()
    }

    func update(after delay: Double = 0) {
        pending?.cancel()
        pending = Task { [weak self] in
            if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
            guard !Task.isCancelled else { return }
            self?.arrange()
        }
    }

    private func arrange() {
        guard let island = island?() else { remove(); return }
        guard let layout = Self.layout(on: island.screen, spacer: item?.button?.window?.frame) else { return }
        let widths = layout.items.map(\.width)
        let gap = MenuBarGap.resolve(widths: widths, screenMaxX: island.screen.frame.maxX, island: island.extent)
        guard let item, let spacer = layout.spacer else {
            // An existing spacer stays: macOS may be hiding it, or the items
            // that made it necessary.
            if item == nil, gap.isNeeded { insert(at: position ?? Double(island.screen.frame.maxX - gap.trailing), width: gap.width) }
            return
        }
        let offset = spacer.maxX - gap.trailing
        if abs(offset) > 1 {
            guard failedLayout != widths else { return }
            attempts += 1
            guard attempts <= Self.maximumAttempts else { failedLayout = widths; attempts = 0; return }
            insert(at: (position ?? 0) + Double(offset), width: gap.width)
            return
        }
        attempts = 0
        failedLayout = nil
        // macOS adds its own padding around the length.
        let difference = gap.width - spacer.width
        if abs(difference) > 1 { item.length = max(0, item.length + difference); update(after: 0.5) }
        if let position { UserDefaults.standard.set(position, forKey: Self.positionKey) }
    }

    /// The position of an item is only read when it is created.
    private func insert(at position: Double, width: CGFloat) {
        remove()
        self.position = position
        generation += 1
        let name = "island-spacer-\(generation)"
        UserDefaults.standard.set(position, forKey: "NSStatusItem Preferred Position \(name)")
        let item = NSStatusBar.system.statusItem(withLength: max(0, width - 16))
        item.autosaveName = name
        item.button?.isEnabled = false
        item.button?.setAccessibilityElement(false)
        self.item = item
        update(after: 0.7)
    }

    private func remove() {
        guard let item else { return }
        NSStatusBar.system.removeStatusItem(item)
        self.item = nil
    }

    /// Visible items from right to left. Reads window positions only, which
    /// needs no permission. Returns nil while the menu bar is hidden.
    private static func layout(on screen: NSScreen, spacer frame: NSRect?) -> (items: [CGRect], spacer: CGRect?)? {
        guard let primary = NSScreen.screens.first,
              let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else { return nil }
        let top = primary.frame.maxY - screen.frame.maxY
        var items: [CGRect] = windows.compactMap { window in
            guard window[kCGWindowLayer as String] as? Int == Int(CGWindowLevelForKey(.statusWindow)),
                  let dictionary = window[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: dictionary),
                  abs(bounds.minY - top) < 3, bounds.height < 60, bounds.width > 0,
                  bounds.minX >= screen.frame.minX, bounds.maxX <= screen.frame.maxX + 1 else { return nil }
            return bounds
        }
        guard !items.isEmpty else { return nil }
        items.sort { $0.minX > $1.minX }
        var spacer: CGRect?
        if let frame, let index = items.firstIndex(where: { abs($0.minX - frame.minX) < 2 && abs($0.width - frame.width) < 2 }) {
            spacer = items.remove(at: index)
        }
        return (items, spacer)
    }
}
