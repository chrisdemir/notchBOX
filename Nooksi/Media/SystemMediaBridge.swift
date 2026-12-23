import Foundation
import OSLog

/// One line of the helper's output.
struct SystemMediaMessage: Decodable, Equatable {
    var empty: Bool?
    var error: String?
    var title: String?
    var artist: String?
    var duration: Double?
    var elapsed: Double?
    var rate: Double?
    var timestamp: Double?
    var playing: Bool?
    var bundle: String?
    var parent: String?
    var artworkKey: String?
    var artwork: String?

    private enum CodingKeys: String, CodingKey {
        case empty, error, title, artist, timestamp, playing, bundle, parent, artworkKey, artwork
        case duration = "Duration", elapsed = "ElapsedTime", rate = "PlaybackRate"
    }
}

/// Reads and controls whatever macOS considers "now playing", in any browser or
/// player. mediaremoted only answers Apple-signed processes, so a small helper
/// runs inside the system perl and reports changes as they happen.
@MainActor
final class SystemMediaBridge: MediaProvider {
    private let continuation: AsyncStream<MediaSnapshot>.Continuation
    let snapshots: AsyncStream<MediaSnapshot>
    /// Called once when the helper cannot be used on this system.
    var onUnavailable: (() -> Void)?
    private(set) var isAvailable = false

    private let logger = Logger(subsystem: "com.chrisdemir.Nooksi", category: "MediaBridge")
    private var process: Process?
    private var input: FileHandle?
    private var readTask: Task<Void, Never>?
    private var restartTask: Task<Void, Never>?
    private var failures = 0
    private var artwork: (key: String, data: Data)?
    private var isStopped = true

    init() {
        (snapshots, continuation) = AsyncStream.makeStream(of: MediaSnapshot.self)
    }

    static var helperURLs: (script: URL, library: URL)? {
        guard let script = Bundle.main.url(forResource: "media-bridge", withExtension: "pl"),
              let library = Bundle.main.url(forResource: "NooksiMediaBridge", withExtension: "dylib") else { return nil }
        return (script, library)
    }

    func start() {
        guard isStopped else { return }
        isStopped = false
        failures = 0
        launch()
    }

    func stop() {
        isStopped = true
        isAvailable = false
        restartTask?.cancel()
        readTask?.cancel()
        // Closing stdin ends the helper.
        try? input?.close()
        input = nil
        process?.terminationHandler = nil
        process = nil
    }

    func refresh() { write("refresh") }

    func send(_ command: MediaCommand) {
        switch command {
        case .playPause: write("toggle")
        case .next: write("next")
        case .previous: write("previous")
        case .seek(let seconds): write(String(format: "seek %.3f", locale: Locale(identifier: "en_US_POSIX"), max(0, seconds)))
        case .setVolume: break
        }
    }

    private func write(_ line: String) {
        guard let input else { return }
        do { try input.write(contentsOf: Data((line + "\n").utf8)) }
        catch { logger.warning("Helper did not accept a command") }
    }

    private func launch() {
        guard let helper = Self.helperURLs else {
            logger.error("Media helper is missing from the app bundle")
            onUnavailable?()
            return
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        process.arguments = [helper.script.path, helper.library.path]
        process.environment = [:]
        let stdin = Pipe(), stdout = Pipe()
        process.standardInput = stdin
        process.standardOutput = stdout
        process.standardError = FileHandle.nullDevice
        process.terminationHandler = { [weak self] _ in
            Task { @MainActor in self?.helperEnded() }
        }
        // A dead helper must surface as a write error, not kill nooksi.
        _ = fcntl(stdin.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        do { try process.run() } catch {
            logger.error("Media helper could not start: \(error.localizedDescription, privacy: .public)")
            onUnavailable?()
            return
        }
        self.process = process
        input = stdin.fileHandleForWriting
        let output = stdout.fileHandleForReading
        readTask = Task { [weak self] in
            do {
                for try await line in output.bytes.lines {
                    guard let self, !Task.isCancelled else { return }
                    self.receive(line)
                }
            } catch { }
        }
    }

    private func helperEnded() {
        guard !isStopped else { return }
        isAvailable = false
        input = nil
        process = nil
        failures += 1
        guard failures < 4 else {
            logger.error("Media helper keeps failing; using browser and player scripting")
            continuation.yield(.empty)
            onUnavailable?()
            return
        }
        restartTask = Task { [weak self, failures] in
            try? await Task.sleep(for: .seconds(failures))
            guard !Task.isCancelled else { return }
            self?.launch()
        }
    }

    private func receive(_ line: String) {
        guard let message = try? JSONDecoder().decode(SystemMediaMessage.self, from: Data(line.utf8)) else { return }
        if message.error != nil {
            failures = 4
            return
        }
        isAvailable = true
        failures = 0
        if let key = message.artworkKey, let encoded = message.artwork, let data = Data(base64Encoded: encoded) {
            artwork = (key, data)
        }
        continuation.yield(Self.snapshot(from: message, artwork: artwork))
    }

    nonisolated static func snapshot(
        from message: SystemMediaMessage,
        artwork: (key: String, data: Data)? = nil,
        now: Date = Date()
    ) -> MediaSnapshot {
        guard let title = message.title, !title.isEmpty else { return .empty }
        let isPlaying = message.playing ?? ((message.rate ?? 0) > 0)
        let matching = artwork.flatMap { $0.key == message.artworkKey ? $0 : nil }
        // Safari plays through a WebKit helper process; its parent is the app.
        let bundle = message.parent ?? message.bundle ?? ""
        return MediaSnapshot(
            title: title,
            artist: message.artist ?? "",
            source: MediaSourceNames.name(for: bundle),
            duration: max(0, message.duration ?? 0),
            elapsed: max(0, message.elapsed ?? 0),
            isPlaying: isPlaying,
            artworkData: matching?.data,
            artworkIdentifier: message.artworkKey,
            capabilities: [.playPause, .previous, .next, .seek],
            observedAt: message.timestamp.map(Date.init(timeIntervalSince1970:)) ?? now
        )
    }
}

enum MediaSourceNames {
    private static let known = [
        "com.apple.Safari": "Safari", "com.apple.WebKit.GPU": "Safari", "com.apple.SafariTechnologyPreview": "Safari",
        "com.google.Chrome": "Chrome", "com.google.Chrome.canary": "Chrome", "com.brave.Browser": "Brave",
        "com.microsoft.edgemac": "Edge", "org.mozilla.firefox": "Firefox", "com.operasoftware.Opera": "Opera",
        "com.vivaldi.Vivaldi": "Vivaldi", "company.thebrowser.Browser": "Arc", "company.thebrowser.dia": "Dia",
        "com.apple.Music": "Apple Music", "com.spotify.client": "Spotify", "com.apple.podcasts": "Podcasts",
        "com.apple.TV": "Apple TV", "com.apple.QuickTimePlayerX": "QuickTime", "org.videolan.vlc": "VLC"
    ]

    static func name(for bundleIdentifier: String) -> String {
        guard !bundleIdentifier.isEmpty else { return "" }
        if let name = known[bundleIdentifier] { return name }
        if let match = known.first(where: { bundleIdentifier.hasPrefix($0.key + ".") }) { return match.value }
        return bundleIdentifier.split(separator: ".").last.map(String.init) ?? ""
    }
}
