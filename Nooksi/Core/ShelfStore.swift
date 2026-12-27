import AppKit
import Combine
import Darwin
import Foundation
import UniformTypeIdentifiers

enum ShelfRetentionPolicy: String, Codable, CaseIterable, Identifiable {
    case session, manual, fifteenMinutes, oneHour, oneDay
    var id: String { rawValue }
    var interval: TimeInterval? {
        switch self {
        case .session, .manual: nil
        case .fifteenMinutes: 900
        case .oneHour: 3600
        case .oneDay: 86400
        }
    }
}

struct ShelfItem: Identifiable, Codable, Equatable {
    let id: UUID
    var url: URL
    let displayName: String
    let contentType: String?
    let addedAt: Date
    var expiresAt: Date?
    var isAvailable: Bool { FileManager.default.fileExists(atPath: url.path) }

    init(url: URL, now: Date = Date(), expiresAt: Date? = nil) {
        id = UUID(); self.url = url; displayName = url.lastPathComponent
        contentType = (try? url.resourceValues(forKeys: [.contentTypeKey]))?.contentType?.identifier
        addedAt = now
        self.expiresAt = expiresAt
    }
}

@MainActor
final class ShelfStore: ObservableObject {
    @Published private(set) var items: [ShelfItem] = []
    private let defaults: UserDefaults
    private let storageKey: String

    init(defaults: UserDefaults = .standard, deviceID: String = DeviceIdentity.current) {
        self.defaults = defaults; storageKey = "shelf.\(deviceID)"
    }

    func load(policy: ShelfRetentionPolicy, now: Date = Date()) {
        guard policy != .session,
              let data = defaults.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode([ShelfItem].self, from: data) else { return }
        items = decoded.filter { item in
            let automaticReferenceIsCurrent = item.expiresAt.map { now < $0 } ?? true
            let policyIsCurrent = policy.interval.map { interval in now.timeIntervalSince(item.addedAt) < interval } ?? true
            return automaticReferenceIsCurrent && policyIsCurrent
        }
        persist(policy: policy)
    }

    @discardableResult
    func add(urls: [URL], policy: ShelfRetentionPolicy, expiresAt: Date? = nil) -> Int {
        var knownURLs = Set(items.map { $0.url.standardizedFileURL })
        let additions = urls.compactMap { url -> ShelfItem? in
            guard url.isFileURL,
                  knownURLs.insert(url.standardizedFileURL).inserted else { return nil }
            return ShelfItem(url: url, expiresAt: expiresAt)
        }
        items.append(contentsOf: additions); persist(policy: policy)
        if !additions.isEmpty { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
        return additions.count
    }

    func remove(_ item: ShelfItem, policy: ShelfRetentionPolicy) { items.removeAll { $0.id == item.id }; persist(policy: policy) }
    func relink(_ item: ShelfItem, to url: URL, policy: ShelfRetentionPolicy) {
        guard url.isFileURL, let index = items.firstIndex(where: { $0.id == item.id }) else { return }
        items[index].url = url; persist(policy: policy)
    }
    func clear(policy: ShelfRetentionPolicy) { items.removeAll(); persist(policy: policy) }
    func expire(policy: ShelfRetentionPolicy, now: Date = Date()) {
        items.removeAll { item in
            let automaticReferenceExpired = item.expiresAt.map { now >= $0 } ?? false
            let policyExpired = policy.interval.map { now.timeIntervalSince(item.addedAt) >= $0 } ?? false
            return automaticReferenceExpired || policyExpired
        }
        persist(policy: policy)
    }

    func apply(policy: ShelfRetentionPolicy) { expire(policy: policy); persist(policy: policy) }

    private func persist(policy: ShelfRetentionPolicy) {
        if policy == .session { defaults.removeObject(forKey: storageKey) }
        else { defaults.set(try? JSONEncoder().encode(items), forKey: storageKey) }
    }
}

@MainActor
final class ScreenshotMonitor {
    var onScreenshot: ((URL) -> Void)?
    private var source: DispatchSourceFileSystemObject?
    private var directoryDescriptor: Int32 = -1
    private var knownPaths: Set<String> = []
    private var startedAt = Date.distantFuture

    func start() {
        guard source == nil, let directory = Self.screenshotDirectory else { return }
        knownPaths = Set(Self.screenshotCandidates(in: directory, newerThan: .distantPast).map(\.path))
        startedAt = Date()

        let descriptor = open(directory.path, O_EVTONLY)
        guard descriptor >= 0 else { return }
        directoryDescriptor = descriptor

        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: descriptor,
            eventMask: [.write, .extend, .rename],
            queue: .global(qos: .utility)
        )
        source.setEventHandler { [weak self] in
            Task {
                try? await Task.sleep(for: .milliseconds(180))
                self?.scanForNewScreenshots()
            }
        }
        source.setCancelHandler { close(descriptor) }
        self.source = source
        source.resume()
    }

    func stop() {
        source?.cancel()
        source = nil
        directoryDescriptor = -1
        knownPaths.removeAll()
    }

    private func scanForNewScreenshots() {
        guard let directory = Self.screenshotDirectory else { return }
        let candidates = Self.screenshotCandidates(in: directory, newerThan: startedAt.addingTimeInterval(-1))
            .filter { knownPaths.insert($0.path).inserted }
        candidates.sorted { $0.lastPathComponent < $1.lastPathComponent }.forEach { onScreenshot?($0) }
    }

    private nonisolated static var screenshotDirectory: URL? {
        if let configured = UserDefaults(suiteName: "com.apple.screencapture")?.string(forKey: "location"),
           !configured.isEmpty {
            return URL(fileURLWithPath: NSString(string: configured).expandingTildeInPath, isDirectory: true)
        }
        return FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
    }

    private nonisolated static func screenshotCandidates(in directory: URL, newerThan date: Date) -> [URL] {
        let keys: Set<URLResourceKey> = [.creationDateKey, .isRegularFileKey]
        let imageExtensions = Set(["png", "jpg", "jpeg", "heic"])
        let prefixes = ["screenshot", "screen shot", "bildschirmfoto", "capture d’écran", "captura de pantalla"]
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: Array(keys),
            options: [.skipsHiddenFiles]
        )) ?? []
        return urls.filter { url in
            guard imageExtensions.contains(url.pathExtension.lowercased()),
                  prefixes.contains(where: { url.lastPathComponent.lowercased().hasPrefix($0) }),
                  let values = try? url.resourceValues(forKeys: keys),
                  values.isRegularFile == true,
                  let createdAt = values.creationDate,
                  createdAt >= date else { return false }
            return true
        }
    }
}

enum ScreenshotCaptureError: LocalizedError {
    case permissionDenied
    case launchFailed(String)

    var errorDescription: String? {
        switch self {
        case .permissionDenied:
            "Bildschirmaufnahme ist nicht erlaubt. Aktiviere nooksi unter Datenschutz & Sicherheit > Bildschirmaufnahme."
        case .launchFailed(let message):
            "Der Screenshot konnte nicht erstellt werden: \(message)"
        }
    }
}

@MainActor
final class ScreenshotCaptureService {
    func hasPermission() -> Bool { CGPreflightScreenCaptureAccess() }

    func requestPermission() -> Bool { CGRequestScreenCaptureAccess() }

    func capture(mode: ScreenshotCaptureMode, settings: ScreenshotSettings) async throws -> URL? {
        // TCC's preflight result can temporarily be stale after moving or rebuilding
        // an app. Request access when needed, but let the system screenshot utility
        // be the source of truth instead of rejecting a valid capture up front.
        if !hasPermission() { _ = requestPermission() }
        let folder: URL
        if let path = settings.destinationPath, !path.isEmpty {
            folder = URL(fileURLWithPath: NSString(string: path).expandingTildeInPath, isDirectory: true)
        } else {
            folder = FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask).first ?? FileManager.default.temporaryDirectory
        }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let formatter = DateFormatter(); formatter.dateFormat = "yyyy-MM-dd 'um' HH.mm.ss"
        let url = folder.appendingPathComponent("nooksi \(formatter.string(from: Date())).png")

        let arguments: [String]
        switch mode {
        case .area: arguments = ["-i", "-s", "-x", url.path]
        case .window: arguments = ["-i", "-w", "-x", url.path]
        case .display: arguments = ["-m", "-x", url.path]
        }

        let status = try await run(arguments)
        guard status == 0, FileManager.default.fileExists(atPath: url.path) else {
            if status == 1, mode != .display { return nil }
            if !hasPermission() { throw ScreenshotCaptureError.permissionDenied }
            throw ScreenshotCaptureError.launchFailed("screencapture beendet mit Status \(status)")
        }
        if settings.copyToClipboard { Self.copyImage(at: url) }
        return url
    }

    @discardableResult
    static func copyImage(at url: URL, to pasteboard: NSPasteboard = .general) -> Bool {
        guard let image = NSImage(contentsOf: url) else { return false }
        pasteboard.clearContents()
        return pasteboard.writeObjects([image])
    }

    private func run(_ arguments: [String]) async throws -> Int32 {
        try await withCheckedThrowingContinuation { continuation in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            process.arguments = arguments
            process.terminationHandler = { process in continuation.resume(returning: process.terminationStatus) }
            do { try process.run() }
            catch { continuation.resume(throwing: ScreenshotCaptureError.launchFailed(error.localizedDescription)) }
        }
    }
}
