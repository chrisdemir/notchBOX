import AppKit
import SwiftUI
import UniformTypeIdentifiers

enum NooksiPasteboardTypes {
    static let shelfItem = NSPasteboard.PasteboardType("com.chrisdemir.Nooksi.shelf-item")

    static var externalFiles: [NSPasteboard.PasteboardType] {
        let promisedTypes = NSFilePromiseReceiver.readableDraggedTypes.map {
            NSPasteboard.PasteboardType(rawValue: $0)
        }
        return [.fileURL] + promisedTypes
    }
}

final class NotchPanel: NSPanel, NSDraggingDestination {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    weak var fileDropDestination: DropHostingView?

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false; backgroundColor = .clear; hasShadow = false
        level = .statusBar; hidesOnDeactivate = false; isMovable = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle, .canJoinAllApplications]
        animationBehavior = .none; acceptsMouseMovedEvents = true
        registerForDraggedTypes(NooksiPasteboardTypes.externalFiles)
    }

    // Register the window as a second destination. Fully transparent areas of
    // an idle NSHostingView are not guaranteed to win AppKit's destination hit
    // test, while the window itself still owns the intended activation frame.
    func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        fileDropDestination?.draggingEntered(sender) ?? []
    }
    func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        fileDropDestination?.draggingUpdated(sender) ?? []
    }
    func draggingExited(_ sender: NSDraggingInfo?) {
        fileDropDestination?.draggingExited(sender)
    }
    func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        fileDropDestination?.performDragOperation(sender) ?? false
    }
    func concludeDragOperation(_ sender: NSDraggingInfo?) {
        fileDropDestination?.concludeDragOperation(sender)
    }
    func wantsPeriodicDraggingUpdates() -> Bool { true }
}

final class DropHostingView: NSHostingView<AnyView> {
    var hoverChanged: ((Bool) -> Void)?
    /// When set, only this strip at the physical top of the hosting view may
    /// start idle hover expansion. The rest of the view remains interactive.
    var idleHoverActivationDepth: CGFloat?
    var dragChanged: ((Bool) -> Void)?
    var filesDropped: (([URL]) -> Void)?
    var interactionChanged: ((Bool) -> Void)?
    var dismissRequested: (() -> Void)?
    private var verticalScroll: CGFloat = 0
    private var receivingFilePromises = false
    private var ignoringInternalDrag = false
    private var externalDragIsInside = false
    private var reportedHover = false
    private var pendingPromiseFiles = 0
    private var promisedURLs: [URL] = []
    private let promiseOperationQueue: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "com.chrisdemir.Nooksi.file-promises"
        queue.maxConcurrentOperationCount = 2
        return queue
    }()

    required init(rootView: AnyView) {
        super.init(rootView: rootView)
        registerForDraggedTypes(NooksiPasteboardTypes.externalFiles)
        addTrackingArea(NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        ))
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func wantsPeriodicDraggingUpdates() -> Bool { true }
    // Controls in this nonactivating panel should act on the first click,
    // even while another application owns keyboard focus.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseEntered(with event: NSEvent) { updateReportedHover(for: event) }
    override func mouseMoved(with event: NSEvent) {
        updateReportedHover(for: event)
        super.mouseMoved(with: event)
    }
    override func mouseExited(with event: NSEvent) { setReportedHover(false) }
    override func mouseDown(with event: NSEvent) { interactionChanged?(true); super.mouseDown(with: event) }
    override func mouseUp(with event: NSEvent) { super.mouseUp(with: event); interactionChanged?(false) }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        if isInternalShelfDrag(sender) {
            ignoringInternalDrag = true
            return []
        }
        guard accepts(sender.draggingPasteboard) else { return [] }
        setExternalDragInside(true)
        return .copy
    }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard !isInternalShelfDrag(sender) else { return [] }
        guard accepts(sender.draggingPasteboard) else { return [] }
        // AppKit can briefly report `draggingExited` while the panel grows.
        // Reasserting the session here keeps the drop mode locked throughout
        // that frame transition without restarting its expansion timer.
        setExternalDragInside(true)
        return .copy
    }
    override func draggingExited(_ sender: NSDraggingInfo?) {
        if ignoringInternalDrag {
            ignoringInternalDrag = false
            return
        }
        if !receivingFilePromises { setExternalDragInside(false) }
    }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard !isInternalShelfDrag(sender) else {
            ignoringInternalDrag = false
            return false
        }
        guard accepts(sender.draggingPasteboard) else {
            setExternalDragInside(false)
            return false
        }
        setExternalDragInside(true)
        let urls = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        let receivers = sender.draggingPasteboard.readObjects(
            forClasses: [NSFilePromiseReceiver.self],
            options: nil
        ) as? [NSFilePromiseReceiver] ?? []

        guard !urls.isEmpty || !receivers.isEmpty else {
            setExternalDragInside(false)
            return false
        }
        if receivers.isEmpty {
            filesDropped?(urls)
            return true
        }

        receivePromisedFiles(receivers, including: urls)
        return true
    }
    override func concludeDragOperation(_ sender: NSDraggingInfo?) {
        if ignoringInternalDrag {
            ignoringInternalDrag = false
            return
        }
        if !receivingFilePromises { setExternalDragInside(false) }
    }

    override func scrollWheel(with event: NSEvent) {
        if event.phase == .began { verticalScroll = 0 }
        verticalScroll += event.scrollingDeltaY
        super.scrollWheel(with: event)
        if event.phase == .ended, verticalScroll > 55 {
            dismissRequested?()
            verticalScroll = 0
        }
    }

    /// Reconciles tracking-area state with the actual pointer position. This
    /// is used by the coordinator because AppKit can omit mouseExited while a
    /// borderless panel is resizing or while a SwiftUI control owns capture.
    func synchronizeHover(withScreenLocation screenLocation: NSPoint) {
        guard let window, window.frame.contains(screenLocation) else {
            setReportedHover(false)
            return
        }
        let windowLocation = window.convertPoint(fromScreen: screenLocation)
        let localLocation = convert(windowLocation, from: nil)
        guard bounds.contains(localLocation) else {
            setReportedHover(false)
            return
        }
        updateReportedHover(at: localLocation)
    }

    private func updateReportedHover(for event: NSEvent) {
        updateReportedHover(at: convert(event.locationInWindow, from: nil))
    }

    private func updateReportedHover(at location: NSPoint) {
        guard let depth = idleHoverActivationDepth else {
            setReportedHover(true)
            return
        }
        let distanceFromTop = isFlipped
            ? location.y - bounds.minY
            : bounds.maxY - location.y
        setReportedHover(distanceFromTop >= 0 && distanceFromTop <= depth)
    }

    private func setReportedHover(_ active: Bool) {
        guard reportedHover != active else { return }
        reportedHover = active
        hoverChanged?(active)
    }

    private func accepts(_ pasteboard: NSPasteboard) -> Bool {
        pasteboard.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) ||
            pasteboard.canReadObject(forClasses: [NSFilePromiseReceiver.self], options: nil)
    }

    private func isInternalShelfDrag(_ sender: NSDraggingInfo) -> Bool {
        if sender.draggingPasteboard.availableType(from: [NooksiPasteboardTypes.shelfItem]) != nil {
            return true
        }
        guard let sourceView = sender.draggingSource as? NSView else { return false }
        return sourceView === self || sourceView.isDescendant(of: self)
    }

    private func setExternalDragInside(_ inside: Bool) {
        guard externalDragIsInside != inside else { return }
        externalDragIsInside = inside
        dragChanged?(inside)
    }

    private func receivePromisedFiles(_ receivers: [NSFilePromiseReceiver], including directURLs: [URL]) {
        let destination = FileManager.default.temporaryDirectory
            .appendingPathComponent("NooksiFilePromises", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        } catch {
            filesDropped?(directURLs)
            setExternalDragInside(false)
            return
        }

        receivingFilePromises = true
        promisedURLs = directURLs
        pendingPromiseFiles = receivers.reduce(0) { $0 + max(1, $1.fileTypes.count) }

        for receiver in receivers {
            receiver.receivePromisedFiles(
                atDestination: destination,
                options: [:],
                operationQueue: promiseOperationQueue
            ) { [weak self] url, error in
                Task { @MainActor in self?.finishPromisedFile(url: url, error: error) }
            }
        }
    }

    private func finishPromisedFile(url: URL, error: Error?) {
        if error == nil { promisedURLs.append(url) }
        pendingPromiseFiles -= 1
        guard pendingPromiseFiles <= 0 else { return }
        receivingFilePromises = false
        externalDragIsInside = false
        let urls = promisedURLs
        promisedURLs.removeAll()
        if urls.isEmpty { dragChanged?(false) }
        else { filesDropped?(urls) }
    }
}
