import AppKit
import SwiftUI
import UniformTypeIdentifiers

enum NotchBoxPasteboardTypes {
    static let shelfItem = NSPasteboard.PasteboardType("com.chrisdemir.NotchBox.shelf-item")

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
        registerForDraggedTypes(NotchBoxPasteboardTypes.externalFiles)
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
    var dragChanged: ((Bool) -> Void)?
    var filesDropped: (([URL]) -> Void)?
    var interactionChanged: ((Bool) -> Void)?
    var dismissRequested: (() -> Void)?
    private var verticalScroll: CGFloat = 0
    private var receivingFilePromises = false
    private var ignoringInternalDrag = false
    private var externalDragIsInside = false
    private var pendingPromiseFiles = 0
    private var promisedURLs: [URL] = []
    private let promiseOperationQueue: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "com.chrisdemir.NotchBox.file-promises"
        queue.maxConcurrentOperationCount = 2
        return queue
    }()

    required init(rootView: AnyView) {
        super.init(rootView: rootView)
        registerForDraggedTypes(NotchBoxPasteboardTypes.externalFiles)
        addTrackingArea(NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        ))
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func wantsPeriodicDraggingUpdates() -> Bool { true }

    override func mouseEntered(with event: NSEvent) { hoverChanged?(true) }
    override func mouseExited(with event: NSEvent) { hoverChanged?(false) }
    override func mouseDown(with event: NSEvent) { interactionChanged?(true); super.mouseDown(with: event) }
    override func mouseUp(with event: NSEvent) { super.mouseUp(with: event); interactionChanged?(false) }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        if isInternalShelfDrag(sender) {
            ignoringInternalDrag = true
            interactionChanged?(false)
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
            interactionChanged?(false)
            return
        }
        if !receivingFilePromises { setExternalDragInside(false) }
    }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard !isInternalShelfDrag(sender) else {
            ignoringInternalDrag = false
            interactionChanged?(false)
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
            interactionChanged?(false)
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

    private func accepts(_ pasteboard: NSPasteboard) -> Bool {
        pasteboard.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) ||
            pasteboard.canReadObject(forClasses: [NSFilePromiseReceiver.self], options: nil)
    }

    private func isInternalShelfDrag(_ sender: NSDraggingInfo) -> Bool {
        if sender.draggingPasteboard.availableType(from: [NotchBoxPasteboardTypes.shelfItem]) != nil {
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
            .appendingPathComponent("NotchBoxFilePromises", isDirectory: true)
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
