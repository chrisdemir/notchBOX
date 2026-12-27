import AppKit

/// The only place that decides whether the pointer is on the island. It works
/// from the real pointer position rather than enter/exit events, which AppKit
/// drops while views move or controls track the mouse.
@MainActor
final class PointerTracker {
    var region: (() -> PointerRegion?)?
    /// False during a full-screen film; then only a dragged file opens the island.
    var acceptsPointer: () -> Bool = { true }
    var insideChanged: ((Bool) -> Void)?
    var controlsChanged: ((Bool) -> Void)?
    var fileDragChanged: ((Bool) -> Void)?
    var pressChanged: ((Bool) -> Void)?
    var clickedOutside: (() -> Void)?
    /// Replaced in tests, which must not move the real pointer.
    var pointerLocation: () -> CGPoint = { NSEvent.mouseLocation }

    private(set) var isInside = false
    private var isOnControls = false
    private var isDragNear = false
    private var isFileDragActive = false
    private var isPressing = false
    private var dragChangeCount = NSPasteboard(name: .drag).changeCount
    private var monitors: [Any] = []
    private weak var panel: NSPanel?

    init(panel: NSPanel) { self.panel = panel }

    func start() {
        guard monitors.isEmpty else { return }
        let mask: NSEvent.EventTypeMask = [
            .mouseMoved, .leftMouseDown, .leftMouseDragged, .leftMouseUp, .rightMouseDown, .rightMouseDragged
        ]
        // Global monitors see events of other apps, local monitors our own.
        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] event in
            let type = event.type
            MainActor.assumeIsolated { self?.handle(type, isLocal: false) }
        }) { monitors.append(monitor) }
        if let monitor = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { [weak self] event in
            let type = event.type
            let isPanel = event.window === self?.panel
            MainActor.assumeIsolated { self?.handle(type, isLocal: isPanel) }
            return event
        }) { monitors.append(monitor) }
    }

    func stop() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors.removeAll()
    }

    private func handle(_ type: NSEvent.EventType, isLocal: Bool) {
        switch type {
        case .leftMouseDown:
            dragChangeCount = NSPasteboard(name: .drag).changeCount
            synchronize()
            if isLocal, isInside { setPressing(true) }
            else if !isInside { clickedOutside?() }
        case .rightMouseDown:
            synchronize()
            if !isInside { clickedOutside?() }
        case .leftMouseDragged:
            if !isFileDragActive {
                let pasteboard = NSPasteboard(name: .drag)
                if pasteboard.changeCount != dragChangeCount {
                    dragChangeCount = pasteboard.changeCount
                    isFileDragActive = NooksiPasteboardTypes.isExternalFileDrag(pasteboard.types ?? [])
                }
            }
            synchronize()
        case .leftMouseUp:
            setPressing(false)
            endFileDrag()
            synchronize()
        default:
            synchronize()
        }
    }

    /// Reconciles everything with the current pointer position. Also called
    /// after the island changed size, because then the pointer did not move.
    func synchronize() {
        if NSEvent.pressedMouseButtons & 1 == 0 {
            // Recover from a mouse-up that another event loop swallowed.
            setPressing(false)
            endFileDrag()
        }
        guard let region = region?() else { return }
        let location = pointerLocation()
        if isFileDragActive {
            let near = region.contains(location, wasInside: isDragNear, isDragging: true)
            if near != isDragNear {
                isDragNear = near
                fileDragChanged?(near)
            }
        }
        let inside = acceptsPointer() && region.contains(location, wasInside: isInside)
        // Everything outside the island belongs to the apps below it.
        let ignores = !(inside || isDragNear || isPressing)
        if panel?.ignoresMouseEvents != ignores { panel?.ignoresMouseEvents = ignores }
        // Reported before entering, so resting on a button never starts to open.
        let onControls = inside && region.isOnControls(location)
        if onControls != isOnControls {
            isOnControls = onControls
            controlsChanged?(onControls)
        }
        if inside != isInside {
            isInside = inside
            insideChanged?(inside)
        }
    }

    private func setPressing(_ pressing: Bool) {
        guard isPressing != pressing else { return }
        isPressing = pressing
        pressChanged?(pressing)
    }

    private func endFileDrag() {
        guard isFileDragActive else { return }
        isFileDragActive = false
        guard isDragNear else { return }
        isDragNear = false
        // The drop itself arrives through the hosting view around the same time
        // as this mouse-up; AppModel waits briefly before treating it as cancelled.
        fileDragChanged?(false)
    }
}
