import AppKit
import Foundation

@MainActor
final class AppleScriptMediaProvider: MediaProvider {
    private let continuation: AsyncStream<MediaSnapshot>.Continuation
    let snapshots: AsyncStream<MediaSnapshot>
    private var observers: [NSObjectProtocol] = []
    private var source = "Music"
    private var refreshTask: Task<Void, Never>?
    private var refreshGeneration = 0
    private var hasSnapshot = false

    init() {
        var continuation: AsyncStream<MediaSnapshot>.Continuation!
        snapshots = AsyncStream { continuation = $0 }
        self.continuation = continuation
    }

    func start() {
        let center = DistributedNotificationCenter.default()
        for name in ["com.apple.Music.playerInfo", "com.spotify.client.PlaybackStateChanged"] {
            observers.append(center.addObserver(forName: .init(name), object: nil, queue: .main) { [weak self] note in
                let sourceName = name.contains("spotify") ? "Spotify" : "Music"
                let snapshot = Self.makeSnapshot(from: note.userInfo, source: sourceName)
                Task { @MainActor in
                    guard let self else { return }
                    self.source = sourceName
                    if let snapshot {
                        self.hasSnapshot = true
                        self.continuation.yield(snapshot)
                    } else {
                        self.hasSnapshot = false
                        self.refresh(force: true)
                    }
                }
            })
        }
        refresh()
    }

    func stop() {
        observers.forEach(DistributedNotificationCenter.default().removeObserver)
        observers.removeAll()
        refreshTask?.cancel()
        refreshTask = nil
        refreshGeneration += 1
        hasSnapshot = false
    }

    func refresh(force: Bool = false) {
        guard let runningSource else {
            refreshTask?.cancel()
            refreshTask = nil
            hasSnapshot = false
            continuation.yield(.empty)
            return
        }

        guard force || !hasSnapshot || source != runningSource else { return }

        source = runningSource
        refreshGeneration += 1
        let generation = refreshGeneration
        refreshTask?.cancel()
        refreshTask = Task { [weak self] in
            let snapshot = await Task.detached(priority: .userInitiated) {
                Self.query(source: runningSource)
            }.value
            guard !Task.isCancelled, let self, generation == self.refreshGeneration else { return }
            self.refreshTask = nil
            self.hasSnapshot = snapshot != nil
            self.continuation.yield(snapshot ?? .empty)
        }
    }

    func send(_ command: MediaCommand) {
        let target = source
        Task { [weak self] in
            let succeeded = await Task.detached(priority: .userInitiated) {
                Self.execute(command: command, source: target)
            }.value
            guard succeeded, !Task.isCancelled, let self else { return }
            try? await Task.sleep(for: .milliseconds(command.isNavigation ? 260 : 120))
            guard !Task.isCancelled else { return }
            self.refresh(force: true)
        }
    }

    private var runningSource: String? {
        let spotifyRunning = !NSRunningApplication.runningApplications(
            withBundleIdentifier: "com.spotify.client"
        ).isEmpty
        let musicRunning = !NSRunningApplication.runningApplications(
            withBundleIdentifier: "com.apple.Music"
        ).isEmpty
        let frontmostIdentifier = NSWorkspace.shared.frontmostApplication?.bundleIdentifier

        if frontmostIdentifier == "com.spotify.client", spotifyRunning { return "Spotify" }
        if frontmostIdentifier == "com.apple.Music", musicRunning { return "Music" }
        if source == "Spotify", spotifyRunning { return "Spotify" }
        if spotifyRunning { return "Spotify" }
        if source == "Music", musicRunning { return "Music" }
        if musicRunning { return "Music" }
        return nil
    }

    nonisolated private static func query(source: String) -> MediaSnapshot? {
        let script: String
        if source == "Spotify" {
            script = """
            tell application id "com.spotify.client"
                if player state is stopped then return {}
                set currentItem to current track
                return {name of currentItem, artist of currentItem, duration of currentItem, player position, player state as string, artwork url of currentItem, sound volume}
            end tell
            """
        } else {
            script = """
            tell application id "com.apple.Music"
                if player state is stopped then return {}
                set currentItem to current track
                return {name of currentItem, artist of currentItem, duration of currentItem, player position, player state as string}
            end tell
            """
        }

        var error: NSDictionary?
        guard let result = NSAppleScript(source: script)?.executeAndReturnError(&error),
              error == nil,
              result.numberOfItems >= 5 else { return nil }

        let volume = source == "Spotify" && result.numberOfItems >= 7
            ? min(max((result.atIndex(7)?.doubleValue ?? 100) / 100, 0), 1)
            : nil
        var capabilities: MediaCapabilities = [.playPause, .previous, .next, .seek]
        if volume != nil { capabilities.insert(.volume) }

        return MediaSnapshot(
            title: result.atIndex(1)?.stringValue ?? "",
            artist: result.atIndex(2)?.stringValue ?? "",
            source: source,
            duration: result.atIndex(3)?.doubleValue ?? 0,
            elapsed: result.atIndex(4)?.doubleValue ?? 0,
            isPlaying: result.atIndex(5)?.stringValue?.lowercased() == "playing",
            volume: volume,
            artworkIdentifier: result.atIndex(6)?.stringValue,
            capabilities: capabilities
        )
    }

    nonisolated private static func execute(command: MediaCommand, source: String) -> Bool {
        let action: String
        switch command {
        case .playPause: action = "playpause"
        case .previous: action = "previous track"
        case .next: action = "next track"
        case .seek(let seconds): action = "set player position to \(max(0, seconds))"
        case .setVolume(let value): action = "set sound volume to \(Int(min(max(value, 0), 1) * 100))"
        }
        let bundleIdentifier = source == "Spotify" ? "com.spotify.client" : "com.apple.Music"
        var error: NSDictionary?
        _ = NSAppleScript(
            source: "tell application id \"\(bundleIdentifier)\" to \(action)"
        )?.executeAndReturnError(&error)
        return error == nil
    }

    nonisolated static func makeSnapshot(
        from info: [AnyHashable: Any]?,
        source: String
    ) -> MediaSnapshot? {
        guard let info,
              let title = (info["Name"] ?? info["name"]) as? String else { return nil }
        let rawDuration = (info["Total Time"] as? NSNumber)?.doubleValue
            ?? (info["Duration"] as? NSNumber)?.doubleValue
            ?? 0
        let duration = source == "Music" || rawDuration > 10_000 ? rawDuration / 1_000 : rawDuration
        let elapsed = (info["Position"] as? NSNumber)?.doubleValue
            ?? (info["Playback Position"] as? NSNumber)?.doubleValue
            ?? (info["Player Position"] as? NSNumber)?.doubleValue
            ?? 0
        let artworkIdentifier = (info["Artwork URL"] ?? info["Album Art URL"]) as? String

        return MediaSnapshot(
            title: title,
            artist: (info["Artist"] ?? info["artist"]) as? String ?? "",
            source: source,
            duration: duration,
            elapsed: elapsed,
            isPlaying: ((info["Player State"] ?? info["player state"]) as? String)?.lowercased() == "playing",
            artworkIdentifier: artworkIdentifier,
            capabilities: [.playPause, .previous, .next, .seek]
        )
    }
}
