import AppKit
import SwiftUI
import UniformTypeIdentifiers

enum NooksiPasteboardTypes {
    static let shelfItem = NSPasteboard.PasteboardType("com.chrisdemir.Nooksi.shelf-item")

    static var externalFiles: [NSPasteboard.PasteboardType] {
        [.fileURL] + NSFilePromiseReceiver.readableDraggedTypes.map { NSPasteboard.PasteboardType(rawValue: $0) }
    }

    /// Looks only at the advertised types and never reads any content.
    static func isExternalFileDrag(_ types: [NSPasteboard.PasteboardType]) -> Bool {
        !types.contains(shelfItem) && !Set(types).isDisjoint(with: externalFiles)
    }
}

/// A transparent panel of constant size. Only the island drawn inside it moves,
/// which keeps window frames, tracking and animation from ever disagreeing.
final class NotchPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .statusBar
        hidesOnDeactivate = false
        isMovable = false
        ignoresMouseEvents = true
        becomesKeyOnlyIfNeeded = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle, .canJoinAllApplications]
        animationBehavior = .none
    }

    // AppKit otherwise pushes windows below the menu bar.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// Hosts the SwiftUI island and is the only drop destination. Opening for a
/// drag is decided by `PointerTracker`; this view just receives the files.
final class NotchHostingView: NSHostingView<AnyView> {
    var filesDropped: (([URL]) -> Void)?
    var volumeScrolled: ((Double) -> Bool)?
    private let promiseQueue: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "com.chrisdemir.Nooksi.file-promises"
        queue.maxConcurrentOperationCount = 2
        return queue
    }()

    required init(rootView: AnyView) {
        super.init(rootView: rootView)
        // The panel has a fixed size; content must never resize the window.
        sizingOptions = []
        registerForDraggedTypes(NooksiPasteboardTypes.externalFiles)
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    // The panel never activates nooksi, so controls must act on the first click.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var safeAreaInsets: NSEdgeInsets { NSEdgeInsets() }

    override func scrollWheel(with event: NSEvent) {
        // Moving the fingers or the wheel up always means louder.
        let upward = event.isDirectionInvertedFromDevice ? -event.scrollingDeltaY : event.scrollingDeltaY
        let step = event.hasPreciseScrollingDeltas ? upward / 320 : upward * 0.03
        if event.momentumPhase == [], abs(event.scrollingDeltaY) > abs(event.scrollingDeltaX),
           volumeScrolled?(step) == true { return }
        super.scrollWheel(with: event)
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { operation(for: sender) }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { operation(for: sender) }
    override func draggingExited(_ sender: NSDraggingInfo?) {}
    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool { operation(for: sender) != [] }
    override func concludeDragOperation(_ sender: NSDraggingInfo?) {}

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard operation(for: sender) != [] else { return false }
        let pasteboard = sender.draggingPasteboard
        let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        if !urls.isEmpty {
            filesDropped?(urls)
            return true
        }
        let receivers = pasteboard.readObjects(forClasses: [NSFilePromiseReceiver.self]) as? [NSFilePromiseReceiver] ?? []
        guard !receivers.isEmpty else { return false }
        receivePromisedFiles(receivers)
        return true
    }

    private func operation(for sender: NSDraggingInfo) -> NSDragOperation {
        NooksiPasteboardTypes.isExternalFileDrag(sender.draggingPasteboard.types ?? []) ? .copy : []
    }

    /// Mail, Photos and the screenshot thumbnail hand over files on request.
    /// Each file is added as soon as it exists; a failing one never blocks others.
    private func receivePromisedFiles(_ receivers: [NSFilePromiseReceiver]) {
        let destination = FileManager.default.temporaryDirectory
            .appendingPathComponent("NooksiFilePromises/\(UUID().uuidString)", isDirectory: true)
        guard (try? FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)) != nil else { return }
        for receiver in receivers {
            receiver.receivePromisedFiles(atDestination: destination, options: [:], operationQueue: promiseQueue) { [weak self] url, error in
                guard error == nil else { return }
                Task { @MainActor in self?.filesDropped?([url]) }
            }
        }
    }
}
