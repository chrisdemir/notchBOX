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
    private var artworkTask: Task<Void, Never>?
    private var artworkCache: [URL: Data] = [:]
    private var activeArtworkURL: URL?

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
                        self.refreshGeneration += 1
                        self.refreshTask?.cancel()
                        self.refreshTask = nil
                        self.publish(snapshot)
                    } else {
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
        artworkTask?.cancel()
        refreshTask = nil
        artworkTask = nil
        activeArtworkURL = nil
        refreshGeneration += 1
    }

    func refresh(force: Bool = false) {
        guard let runningSource else {
            refreshTask?.cancel()
            refreshTask = nil
            artworkTask?.cancel()
            artworkTask = nil
            activeArtworkURL = nil
            continuation.yield(.empty)
            return
        }

        if refreshTask != nil, !force { return }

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
            if let snapshot { self.publish(snapshot) }
            else {
                self.continuation.yield(.empty)
            }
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
                set playbackState to player state as string
                set currentVolume to sound volume
                try
                    set currentItem to current track
                    return {name of currentItem, artist of currentItem, duration of currentItem, player position, playbackState, artwork url of currentItem, currentVolume}
                on error
                    return {"Spotify", "", 0, 0, playbackState, "", currentVolume}
                end try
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

        let rawDuration = result.atIndex(3)?.doubleValue ?? 0
        return MediaSnapshot(
            title: result.atIndex(1)?.stringValue ?? "",
            artist: result.atIndex(2)?.stringValue ?? "",
            source: source,
            duration: normalizedDuration(rawDuration, source: source),
            elapsed: result.atIndex(4)?.doubleValue ?? 0,
            isPlaying: result.atIndex(5)?.stringValue?.lowercased() == "playing",
            volume: volume,
            artworkIdentifier: result.atIndex(6)?.stringValue,
            capabilities: capabilities
        )
    }

    nonisolated static func normalizedDuration(_ rawDuration: Double, source: String) -> Double {
        let safeDuration = max(0, rawDuration)
        return source == "Spotify" && safeDuration > 10_000
            ? safeDuration / 1_000
            : safeDuration
    }

    private func publish(_ snapshot: MediaSnapshot) {
        guard let identifier = snapshot.artworkIdentifier,
              let url = URL(string: identifier),
              let scheme = url.scheme?.lowercased(),
              scheme == "https" || scheme == "http" else {
            activeArtworkURL = nil
            artworkTask?.cancel()
            artworkTask = nil
            continuation.yield(snapshot)
            return
        }

        let artworkChanged = activeArtworkURL != url
        if artworkChanged {
            artworkTask?.cancel()
            artworkTask = nil
            activeArtworkURL = url
        }
        if let data = artworkCache[url] {
            var enriched = snapshot
            enriched.artworkData = data
            continuation.yield(enriched)
            return
        }

        continuation.yield(snapshot)
        guard artworkTask == nil else { return }
        artworkTask = Task { [weak self] in
            guard let self else { return }
            do {
                let (data, response) = try await URLSession.shared.data(from: url)
                guard !Task.isCancelled,
                      self.activeArtworkURL == url,
                      data.count <= 10_000_000,
                      (response as? HTTPURLResponse)?.statusCode == 200,
                      NSImage(data: data) != nil else { return }
                if self.artworkCache.count >= 8 {
                    self.artworkCache.remove(at: self.artworkCache.startIndex)
                }
                self.artworkCache[url] = data
                self.artworkTask = nil
                var enriched = snapshot
                enriched.artworkData = data
                self.continuation.yield(enriched)
            } catch {
                guard self.activeArtworkURL == url else { return }
                self.artworkTask = nil
            }
        }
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
        let duration = source == "Music"
            ? rawDuration / 1_000
            : normalizedDuration(rawDuration, source: source)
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
