import AppKit
import Combine
import CryptoKit
import Foundation

struct ClipboardEntry: Identifiable, Codable, Equatable, Sendable {
    enum Kind: String, Codable, Sendable { case text, image, files }

    let id: UUID
    let kind: Kind
    var text: String?
    var fileURLs: [URL]
    var imageURL: URL?
    let fingerprint: String
    var createdAt: Date
    var isPinned: Bool

    var title: String {
        switch kind {
        case .text:
            let compact = text?.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return compact.isEmpty ? String(localized: "Text") : compact
        case .image: return String(localized: "Bild")
        case .files:
            if fileURLs.count == 1 { return fileURLs[0].lastPathComponent }
            return String(format: String(localized: "%lld Dateien"), fileURLs.count)
        }
    }
}

@MainActor
final class ClipboardStore: ObservableObject {
    static let maximumEntryCount = 25

    @Published private(set) var entries: [ClipboardEntry] = []
    @Published private(set) var isMonitoring = false
    var onEntryCaptured: ((ClipboardEntry) -> Void)?

    private let defaults: UserDefaults
    private let storageKey: String
    private let storageDirectory: URL
    private let pasteboard: NSPasteboard
    private var monitor: Timer?
    private var lastChangeCount = -1
    private let activeApplication: () -> String?
    /// Every app that was in front since the last look at the pasteboard.
    private var recentApplications: Set<String> = []
    private var activationObserver: NSObjectProtocol?

    init(
        defaults: UserDefaults = .standard,
        deviceID: String = DeviceIdentity.current,
        storageDirectory: URL? = nil,
        pasteboard: NSPasteboard = .general,
        activeApplication: @escaping () -> String? = { NSWorkspace.shared.frontmostApplication?.bundleIdentifier }
    ) {
        self.activeApplication = activeApplication
        self.defaults = defaults
        self.storageKey = "clipboard.\(deviceID)"
        self.pasteboard = pasteboard
        self.storageDirectory = storageDirectory ?? Self.defaultStorageDirectory
        entries = defaults.data(forKey: storageKey)
            .flatMap { try? JSONDecoder().decode([ClipboardEntry].self, from: $0) } ?? []
        entries = Array(entries.prefix(Self.maximumEntryCount))
        removeMissingImages()
    }

    func setMonitoring(_ enabled: Bool) {
        guard enabled != isMonitoring else { return }
        isMonitoring = enabled
        monitor?.invalidate()
        monitor = nil
        stopObservingApplications()
        guard enabled else { return }
        lastChangeCount = pasteboard.changeCount
        recentApplications = Set([activeApplication()].compactMap { $0 })
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] notification in
            let application = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            guard let identifier = application?.bundleIdentifier else { return }
            MainActor.assumeIsolated { self?.noteActivation(of: identifier) }
        }
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.pollPasteboard() }
        }
        RunLoop.main.add(timer, forMode: .common)
        monitor = timer
    }

    func stop() {
        monitor?.invalidate()
        monitor = nil
        isMonitoring = false
        stopObservingApplications()
    }

    private func stopObservingApplications() {
        if let activationObserver { NSWorkspace.shared.notificationCenter.removeObserver(activationObserver) }
        activationObserver = nil
        recentApplications = []
    }

    func noteActivation(of identifier: String) { recentApplications.insert(identifier) }

    @discardableResult
    func addText(_ text: String, now: Date = Date()) -> ClipboardEntry? {
        let normalized = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty, normalized.utf8.count <= 1_000_000 else { return nil }
        return accept(.init(
            id: UUID(),
            kind: .text,
            text: normalized,
            fileURLs: [],
            imageURL: nil,
            fingerprint: Self.fingerprint(Data(normalized.utf8)),
            createdAt: now,
            isPinned: false
        ))
    }

    @discardableResult
    func addFiles(_ urls: [URL], now: Date = Date()) -> ClipboardEntry? {
        let files = Array(urls.filter(\.isFileURL).prefix(100))
        guard !files.isEmpty else { return nil }
        let identity = files.map { $0.standardizedFileURL.path }.joined(separator: "\u{1F}")
        return accept(.init(
            id: UUID(),
            kind: .files,
            text: nil,
            fileURLs: files,
            imageURL: nil,
            fingerprint: Self.fingerprint(Data(identity.utf8)),
            createdAt: now,
            isPinned: false
        ))
    }

    @discardableResult
    func addImageData(_ data: Data, now: Date = Date()) -> ClipboardEntry? {
        guard !data.isEmpty, data.count <= 25_000_000 else { return nil }
        let fingerprint = Self.fingerprint(data)
        if let existing = entries.first(where: { $0.fingerprint == fingerprint }) {
            return accept(existing, now: now)
        }
        do {
            try FileManager.default.createDirectory(at: storageDirectory, withIntermediateDirectories: true)
            let id = UUID()
            let url = storageDirectory.appendingPathComponent("\(id.uuidString).png")
            try data.write(to: url, options: .atomic)
            return accept(.init(
                id: id,
                kind: .image,
                text: nil,
                fileURLs: [],
                imageURL: url,
                fingerprint: fingerprint,
                createdAt: now,
                isPinned: false
            ))
        } catch {
            return nil
        }
    }

    func copy(_ entry: ClipboardEntry) {
        pasteboard.clearContents()
        switch entry.kind {
        case .text:
            if let text = entry.text { pasteboard.setString(text, forType: .string) }
        case .image:
            if let url = entry.imageURL, let image = NSImage(contentsOf: url) { pasteboard.writeObjects([image]) }
        case .files:
            pasteboard.writeObjects(entry.fileURLs as [NSURL])
        }
        lastChangeCount = pasteboard.changeCount
    }

    func togglePinned(_ entry: ClipboardEntry) {
        guard let index = entries.firstIndex(where: { $0.id == entry.id }) else { return }
        entries[index].isPinned.toggle()
        sortEntries()
        persist()
    }

    func remove(_ entry: ClipboardEntry) {
        entries.removeAll { $0.id == entry.id }
        removeOwnedImage(for: entry)
        persist()
    }

    func clear() {
        entries.forEach(removeOwnedImage)
        entries.removeAll()
        persist()
    }

    func materializedURLs(for entry: ClipboardEntry) throws -> [URL] {
        switch entry.kind {
        case .files: return entry.fileURLs
        case .image:
            guard let source = entry.imageURL else { return [] }
            let directory = storageDirectory.appendingPathComponent("Shelf Imports", isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let destination = directory.appendingPathComponent("Clipboard \(entry.id.uuidString).png")
            if !FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.copyItem(at: source, to: destination)
            }
            return [destination]
        case .text:
            guard let text = entry.text else { return [] }
            let directory = storageDirectory.appendingPathComponent("Shelf Imports", isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyy-MM-dd HH.mm.ss"
            let url = directory.appendingPathComponent("Clipboard \(formatter.string(from: entry.createdAt)).txt")
            if !FileManager.default.fileExists(atPath: url.path) {
                try text.write(to: url, atomically: true, encoding: .utf8)
            }
            return [url]
        }
    }

    static func shouldIgnore(typeIdentifiers: [String]) -> Bool {
        let sensitiveMarkers = ["concealed", "transient", "autogenerated", "password", "keepass", "private"]
        return typeIdentifiers.contains { identifier in
            let value = identifier.lowercased()
            return sensitiveMarkers.contains(where: value.contains)
        }
    }

    /// Apple's "Passwords" copies passwords as plain text without any marker, so
    /// the app they come from has to be recognised instead.
    static func isPasswordManager(_ bundleIdentifier: String) -> Bool {
        let value = bundleIdentifier.lowercased()
        return passwordManagers.contains { value == $0 || value.hasPrefix($0 + ".") || value.hasPrefix($0 + "-") }
    }

    private static let passwordManagers = [
        "com.apple.passwords", "com.apple.keychainaccess", "com.1password", "com.agilebits",
        "com.bitwarden", "org.keepassxc", "com.hicknhacksoftware.macpass", "com.markmcguill.strongbox",
        "com.dashlane", "com.lastpass", "in.sinew.enpass", "me.proton.pass", "com.nordpass", "com.nordsec.nordpass",
        "com.outercorner.secrets", "com.keepersecurity", "com.callpod", "com.siber.roboform"
    ]

    /// The form of the passwords Apple suggests, such as "abcdef-ghiJkl-mnop1q".
    /// This catches them from Safari and other devices as well.
    static func looksLikeSuggestedPassword(_ text: String) -> Bool {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.wholeMatch(of: /[A-Za-z0-9]{6}-[A-Za-z0-9]{6}-[A-Za-z0-9]{6}/) != nil
            && value.contains(where: \.isNumber) && value.contains(where: \.isUppercase) && value.contains(where: \.isLowercase)
    }

    /// The menu-bar window of "Passwords" need not become the active app. Its
    /// open window is visible in the window list, which needs no permission.
    private static func isPasswordMenuOpen() -> Bool {
        let processes = Set(NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Passwords.MenuBarExtra").map(\.processIdentifier))
        guard !processes.isEmpty,
              let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else { return false }
        return windows.contains { window in
            guard let owner = window[kCGWindowOwnerPID as String] as? pid_t, processes.contains(owner),
                  let dictionary = window[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: dictionary) else { return false }
            return bounds.height > 60
        }
    }

    func pollPasteboard() {
        // Someone may copy and switch apps between two looks, so every app that
        // was in front in the meantime counts as a possible source.
        let current = Set([activeApplication()].compactMap { $0 })
        let sources = recentApplications.union(current)
        recentApplications = current
        guard pasteboard.changeCount != lastChangeCount else { return }
        lastChangeCount = pasteboard.changeCount
        let typeIdentifiers = (pasteboard.types ?? []).map(\.rawValue)
        guard !Self.shouldIgnore(typeIdentifiers: typeIdentifiers),
              !sources.contains(where: Self.isPasswordManager), !Self.isPasswordMenuOpen() else { return }

        if let objects = pasteboard.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) as? [URL], !objects.isEmpty {
            if let entry = addFiles(objects) { onEntryCaptured?(entry) }
            return
        }

        if let png = pasteboard.data(forType: .png) {
            if let entry = addImageData(png) { onEntryCaptured?(entry) }
            return
        }
        if let tiff = pasteboard.data(forType: .tiff),
           let representation = NSBitmapImageRep(data: tiff),
           let png = representation.representation(using: .png, properties: [:]) {
            if let entry = addImageData(png) { onEntryCaptured?(entry) }
            return
        }
        if let text = pasteboard.string(forType: .string), !Self.looksLikeSuggestedPassword(text), let entry = addText(text) {
            onEntryCaptured?(entry)
        }
    }

    @discardableResult
    private func accept(_ entry: ClipboardEntry, now: Date? = nil) -> ClipboardEntry {
        var incoming = entry
        if let now { incoming.createdAt = now }
        if let index = entries.firstIndex(where: { $0.fingerprint == incoming.fingerprint }) {
            var existing = entries.remove(at: index)
            existing.createdAt = incoming.createdAt
            entries.insert(existing, at: 0)
            persist()
            return existing
        }
        entries.insert(incoming, at: 0)
        trimToLimit()
        persist()
        return incoming
    }

    private func trimToLimit() {
        while entries.count > Self.maximumEntryCount {
            let removalIndex = entries.lastIndex(where: { !$0.isPinned }) ?? entries.index(before: entries.endIndex)
            let removed = entries.remove(at: removalIndex)
            removeOwnedImage(for: removed)
        }
    }

    private func sortEntries() {
        entries.sort {
            if $0.isPinned != $1.isPinned { return $0.isPinned && !$1.isPinned }
            return $0.createdAt > $1.createdAt
        }
    }

    private func removeMissingImages() {
        entries.removeAll { entry in
            entry.kind == .image && !(entry.imageURL.map { FileManager.default.fileExists(atPath: $0.path) } ?? false)
        }
        persist()
    }

    private func removeOwnedImage(for entry: ClipboardEntry) {
        guard entry.kind == .image, let url = entry.imageURL,
              url.deletingLastPathComponent().standardizedFileURL == storageDirectory.standardizedFileURL else { return }
        try? FileManager.default.removeItem(at: url)
    }

    private func persist() {
        defaults.set(try? JSONEncoder().encode(entries), forKey: storageKey)
    }

    private static func fingerprint(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private static var defaultStorageDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("nooksi/Clipboard", isDirectory: true)
    }
}
