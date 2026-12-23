import AppKit
import Foundation
import OSLog

@MainActor
final class BrowserMediaProvider: MediaProvider {
    struct Browser: Equatable, Sendable {
        enum ScriptKind: Sendable { case safari, chromium }
        let bundleIdentifier: String
        let displayName: String
        let scriptKind: ScriptKind
    }

    private struct TabTarget: Equatable, Sendable {
        let browser: Browser
        let windowIndex: Int32
        let tabIndex: Int32
    }

    private struct QueryResult: Sendable {
        let json: String
        let target: TabTarget
    }

    private struct VideoState: Decodable, Sendable {
        let videoID: String
        let title: String
        let artist: String
        let pageURL: String
        let thumbnailURL: String
        let duration: Double
        let elapsed: Double
        let isPlaying: Bool
        let volume: Double
        let hasVideo: Bool
    }

    private let continuation: AsyncStream<MediaSnapshot>.Continuation
    let snapshots: AsyncStream<MediaSnapshot>
    private let logger = Logger(subsystem: "com.chrisdemir.Nooksi", category: "BrowserMedia")
    private var currentTarget: TabTarget?
    private var refreshTask: Task<Void, Never>?
    private var scheduledRefreshTask: Task<Void, Never>?
    private var refreshInFlight = false
    private var refreshRequested = false
    private var refreshGeneration = 0
    private var lastRefreshAt = Date.distantPast
    private var commandTask: Task<Void, Never>?
    private var pendingCommands: [MediaCommand] = []
    private var commandInFlight = false
    private var commandGeneration = 0
    private var artworkTask: Task<Void, Never>?
    private var artworkCache: [URL: Data] = [:]
    private var activeArtworkURL: URL?
    private var pendingArtworkURL: URL?
    private var latestArtworkSnapshot: MediaSnapshot?
    private var artworkGeneration = 0

    init() {
        var continuation: AsyncStream<MediaSnapshot>.Continuation!
        snapshots = AsyncStream { continuation = $0 }
        self.continuation = continuation
    }

    func start() {
        continuation.yield(.empty)
        refreshImmediately()
    }

    func stop() {
        refreshTask?.cancel()
        scheduledRefreshTask?.cancel()
        commandTask?.cancel()
        artworkTask?.cancel()
        artworkGeneration += 1
        refreshGeneration += 1
        commandGeneration += 1
        refreshTask = nil
        scheduledRefreshTask = nil
        commandTask = nil
        artworkTask = nil
        activeArtworkURL = nil
        pendingArtworkURL = nil
        latestArtworkSnapshot = nil
        refreshInFlight = false
        refreshRequested = false
        commandInFlight = false
        pendingCommands.removeAll()
        currentTarget = nil
    }

    func cancelPendingRefresh() {
        refreshTask?.cancel()
        scheduledRefreshTask?.cancel()
        scheduledRefreshTask = nil
        refreshGeneration += 1
        refreshRequested = false
    }

    func refresh() {
        requestRefresh(force: false)
    }

    func refreshImmediately() {
        requestRefresh(force: true)
    }

    private func requestRefresh(force: Bool) {
        if !force, currentTarget != nil, Date().timeIntervalSince(lastRefreshAt) < 0.8 {
            return
        }
        if refreshInFlight {
            refreshRequested = true
            return
        }

        let runningIdentifiers = NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier)
        let browsers = Self.availableBrowsers(
            frontmostBundleIdentifier: NSWorkspace.shared.frontmostApplication?.bundleIdentifier,
            runningBundleIdentifiers: runningIdentifiers,
            preferred: currentTarget?.browser
        )
        guard !browsers.isEmpty else {
            currentTarget = nil
            continuation.yield(.empty)
            return
        }

        let cachedTarget = currentTarget
        let generation = refreshGeneration
        refreshInFlight = true
        refreshTask = Task { [weak self] in
            let result = await Task.detached(priority: .userInitiated) {
                Self.findVideo(in: browsers, cachedTarget: cachedTarget)
            }.value
            let wasCancelled = Task.isCancelled
            guard let self else { return }
            finishRefresh(result, generation: generation, wasCancelled: wasCancelled)
        }
    }

    func send(_ command: MediaCommand) {
        guard currentTarget != nil else {
            sendFallbackMediaKey(for: command)
            return
        }
        // A new interaction makes the delayed reconciliation obsolete. Keeping it
        // would let a tab scan compete with the next slider command for Apple Events.
        scheduledRefreshTask?.cancel()
        scheduledRefreshTask = nil
        enqueue(command)
        runNextCommandIfNeeded()
    }

    private func enqueue(_ command: MediaCommand) {
        switch command {
        case .setVolume:
            pendingCommands.removeAll { if case .setVolume = $0 { true } else { false } }
        case .seek:
            pendingCommands.removeAll { if case .seek = $0 { true } else { false } }
        case .playPause, .previous, .next:
            break
        }
        pendingCommands.append(command)
    }

    private func runNextCommandIfNeeded() {
        guard !commandInFlight,
              let target = currentTarget,
              !pendingCommands.isEmpty else { return }

        let command = pendingCommands.removeFirst()
        let javaScript = Self.commandJavaScript(command)
        guard !javaScript.isEmpty else {
            runNextCommandIfNeeded()
            return
        }

        let generation = commandGeneration
        commandInFlight = true
        commandTask = Task { [weak self] in
            let succeeded = await Task.detached(priority: .userInitiated) {
                Self.execute(javaScript: javaScript, in: target)
            }.value
            guard let self else { return }
            finishCommand(command, succeeded: succeeded, generation: generation)
        }
    }

    private func finishCommand(_ command: MediaCommand, succeeded: Bool, generation: Int) {
        guard generation == commandGeneration else { return }
        commandInFlight = false
        commandTask = nil
        if !succeeded { sendFallbackMediaKey(for: command) }

        if pendingCommands.isEmpty {
            scheduleRefresh(afterNavigation: command.isNavigation)
        } else {
            runNextCommandIfNeeded()
        }
    }

    private func finishRefresh(
        _ result: QueryResult?,
        generation: Int,
        wasCancelled: Bool
    ) {
        let shouldRefreshAgain = refreshRequested
        refreshInFlight = false
        refreshRequested = false
        refreshTask = nil

        if generation == refreshGeneration, !wasCancelled {
            consume(result)
            lastRefreshAt = Date()
        }
        if shouldRefreshAgain {
            requestRefresh(force: true)
        }
    }

    nonisolated static func availableBrowsers(
        frontmostBundleIdentifier: String?,
        runningBundleIdentifiers: [String],
        preferred: Browser? = nil
    ) -> [Browser] {
        let running = Set(runningBundleIdentifiers)
        var result: [Browser] = []

        func append(_ browser: Browser?) {
            guard let browser,
                  running.contains(browser.bundleIdentifier),
                  !result.contains(browser) else { return }
            result.append(browser)
        }

        append(frontmostBundleIdentifier.flatMap { knownBrowsers[$0] })
        append(preferred)
        for identifier in runningBundleIdentifiers {
            append(knownBrowsers[identifier])
        }
        return result
    }

    nonisolated static func snapshot(title: String, url: String, browserName: String) -> MediaSnapshot? {
        guard let pageURL = URL(string: url),
              ["http", "https"].contains(pageURL.scheme?.lowercased() ?? ""),
              let host = pageURL.host?.lowercased() else { return nil }
        let service: String
        if host == "youtube.com" || host.hasSuffix(".youtube.com") || host == "youtu.be" {
            service = host == "music.youtube.com" ? "YouTube Music" : "YouTube"
        } else if host == "open.spotify.com" {
            service = "Spotify"
        } else if host == "suno.com" || host.hasSuffix(".suno.com") {
            service = "Suno"
        } else if host == "tiktok.com" || host.hasSuffix(".tiktok.com") {
            service = "TikTok"
        } else {
            service = "Browser"
        }
        let cleanedTitle = title
            .replacingOccurrences(of: " - YouTube Music", with: "")
            .replacingOccurrences(of: " - YouTube", with: "")
            .replacingOccurrences(of: " | Spotify", with: "")
            .replacingOccurrences(of: " - Spotify", with: "")
            .replacingOccurrences(of: " | TikTok", with: "")
            .replacingOccurrences(of: " | Suno", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return MediaSnapshot(
            title: cleanedTitle.isEmpty ? service : cleanedTitle,
            source: "\(service) · \(browserName)",
            capabilities: [.playPause, .previous, .next]
        )
    }

    private func consume(_ result: QueryResult?) {
        guard let result,
              let data = result.json.data(using: .utf8),
              let state = try? JSONDecoder().decode(VideoState.self, from: data),
              state.hasVideo,
              let snapshot = Self.snapshot(state: state, browserName: result.target.browser.displayName) else {
            currentTarget = nil
            continuation.yield(.empty)
            return
        }
        currentTarget = result.target
        publish(
            snapshot,
            thumbnailURL: Self.resolvedThumbnailURL(
                pageURL: state.pageURL,
                metadataURL: state.thumbnailURL,
                videoID: state.videoID
            )
        )
    }

    private nonisolated static func snapshot(state: VideoState, browserName: String) -> MediaSnapshot? {
        guard let base = snapshot(title: state.title, url: state.pageURL, browserName: browserName) else { return nil }
        return MediaSnapshot(
            title: base.title,
            artist: state.artist,
            source: base.source,
            duration: max(0, state.duration),
            elapsed: max(0, state.elapsed),
            isPlaying: state.isPlaying,
            volume: min(max(state.volume, 0), 1),
            capabilities: [.playPause, .previous, .next, .seek, .volume]
        )
    }

    private nonisolated static func findVideo(in browsers: [Browser], cachedTarget: TabTarget?) -> QueryResult? {
        var idleResult: QueryResult?
        if let cachedTarget,
           browsers.contains(cachedTarget.browser),
           let result = query(target: cachedTarget),
           isSupportedMedia(json: result.json) {
            if isPlaying(json: result.json) { return result }
            idleResult = result
        }

        for browser in browsers {
            guard let result = scan(browser: browser) else { continue }
            if isPlaying(json: result.json) { return result }
            if idleResult == nil { idleResult = result }
        }
        return idleResult
    }

    private nonisolated static func query(target: TabTarget) -> QueryResult? {
        guard let descriptor = executeAppleScript(targetScript(javaScript: videoStateJavaScript, target: target)),
              let json = descriptor.stringValue else { return nil }
        return QueryResult(json: stripPlaybackPrefix(json), target: target)
    }

    private nonisolated static func scan(browser: Browser) -> QueryResult? {
        guard let descriptor = executeAppleScript(scanScript(for: browser)), descriptor.numberOfItems >= 3,
              let rawJSON = descriptor.atIndex(1)?.stringValue else { return nil }
        let windowIndex = descriptor.atIndex(2)?.int32Value ?? 0
        let tabIndex = descriptor.atIndex(3)?.int32Value ?? 0
        guard windowIndex > 0, tabIndex > 0 else { return nil }
        return QueryResult(
            json: stripPlaybackPrefix(rawJSON),
            target: TabTarget(browser: browser, windowIndex: windowIndex, tabIndex: tabIndex)
        )
    }

    private nonisolated static func isSupportedMedia(json: String) -> Bool {
        guard let data = json.data(using: .utf8),
              let state = try? JSONDecoder().decode(VideoState.self, from: data) else { return false }
        return state.hasVideo && snapshot(title: state.title, url: state.pageURL, browserName: "Browser") != nil
    }

    private nonisolated static func isPlaying(json: String) -> Bool {
        guard let data = json.data(using: .utf8),
              let state = try? JSONDecoder().decode(VideoState.self, from: data) else { return false }
        return state.isPlaying
    }

    private nonisolated static func execute(javaScript: String, in target: TabTarget) -> Bool {
        executeAppleScript(targetScript(javaScript: javaScript, target: target))?.booleanValue == true
    }

    private nonisolated static func executeAppleScript(_ source: String) -> NSAppleEventDescriptor? {
        var error: NSDictionary?
        let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
        return error == nil ? result : nil
    }

    private nonisolated static func targetScript(javaScript: String, target: TabTarget) -> String {
        let escaped = appleScriptEscaped(javaScript)
        switch target.browser.scriptKind {
        case .safari:
            return "tell application id \"\(target.browser.bundleIdentifier)\" to do JavaScript \"\(escaped)\" in tab \(target.tabIndex) of window \(target.windowIndex)"
        case .chromium:
            return "tell application id \"\(target.browser.bundleIdentifier)\" to execute tab \(target.tabIndex) of window \(target.windowIndex) javascript \"\(escaped)\""
        }
    }

    private nonisolated static func scanScript(for browser: Browser) -> String {
        let escaped = appleScriptEscaped(videoStateJavaScript)
        let runJavaScript: String
        switch browser.scriptKind {
        case .safari:
            runJavaScript = "do JavaScript \"\(escaped)\" in tab ti of window wi"
        case .chromium:
            runJavaScript = "execute tab ti of window wi javascript \"\(escaped)\""
        }
        return """
        tell application id "\(browser.bundleIdentifier)"
            if not running then return {}
            set idleMatch to missing value
            repeat with wi from 1 to count of windows
                repeat with ti from 1 to count of tabs of window wi
                    try
                        set tabURL to URL of tab ti of window wi
                        if tabURL starts with "http://" or tabURL starts with "https://" then
                            set payload to \(runJavaScript)
                            if payload starts with "P|" then return {payload, wi, ti}
                            if payload starts with "I|" and idleMatch is missing value then set idleMatch to {payload, wi, ti}
                        end if
                    end try
                end repeat
            end repeat
            if idleMatch is not missing value then return idleMatch
            return {}
        end tell
        """
    }

    private nonisolated static func appleScriptEscaped(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: " ")
    }

    private nonisolated static func stripPlaybackPrefix(_ value: String) -> String {
        value.hasPrefix("P|") || value.hasPrefix("I|") || value.hasPrefix("N|")
            ? String(value.dropFirst(2))
            : value
    }

    private nonisolated static let knownBrowsers: [String: Browser] = [
        "com.apple.Safari": Browser(bundleIdentifier: "com.apple.Safari", displayName: "Safari", scriptKind: .safari),
        "com.google.Chrome": Browser(bundleIdentifier: "com.google.Chrome", displayName: "Google Chrome", scriptKind: .chromium),
        "com.google.Chrome.canary": Browser(bundleIdentifier: "com.google.Chrome.canary", displayName: "Google Chrome Canary", scriptKind: .chromium),
        "com.brave.Browser": Browser(bundleIdentifier: "com.brave.Browser", displayName: "Brave", scriptKind: .chromium),
        "com.microsoft.edgemac": Browser(bundleIdentifier: "com.microsoft.edgemac", displayName: "Microsoft Edge", scriptKind: .chromium),
        "company.thebrowser.Browser": Browser(bundleIdentifier: "company.thebrowser.Browser", displayName: "Arc", scriptKind: .chromium),
        "company.thebrowser.dia": Browser(bundleIdentifier: "company.thebrowser.dia", displayName: "Dia", scriptKind: .chromium)
    ]

    private nonisolated static let videoStateJavaScript = """
    (()=>{const mediaElements=[...document.querySelectorAll("video,audio")];const media=mediaElements.find(m=>!m.paused&&!m.ended)||mediaElements.find(m=>m.currentTime>0&&!m.ended)||mediaElements[0];const text=s=>(document.querySelector(s)?.textContent||"").trim();const attr=(s,a)=>(document.querySelector(s)?.getAttribute(a)||"");const meta=s=>(document.querySelector(`meta[property="${s}"]`)?.content||"");const player=document.querySelector("#movie_player");const videoData=player&&typeof player.getVideoData==="function"?(player.getVideoData()||{}):{};const mediaMetadata=navigator.mediaSession&&navigator.mediaSession.metadata?navigator.mediaSession.metadata:null;const artwork=mediaMetadata&&mediaMetadata.artwork&&mediaMetadata.artwork.length?mediaMetadata.artwork[mediaMetadata.artwork.length-1].src:"";const videoID=videoData.video_id||"";const spotifyTitle=text('[data-testid="context-item-info-title"] a')||text('[data-testid="now-playing-widget"] a[href*="/track/"]');const spotifyArtist=text('[data-testid="context-item-link"]')||text('[data-testid="now-playing-widget"] a[href*="/artist/"]');const spotifyArtwork=attr('img[data-testid="cover-art-image"]','src')||attr('[data-testid="now-playing-widget"] img','src');const thumbnailURL=videoID?`https://i.ytimg.com/vi/${encodeURIComponent(videoID)}/hqdefault.jpg`:(artwork||spotifyArtwork||media?.poster||document.querySelector('meta[itemprop="thumbnailUrl"]')?.content||meta("og:image"));const state={videoID,title:videoData.title||(mediaMetadata&&mediaMetadata.title)||spotifyTitle||meta("og:title")||document.title,artist:videoData.author||(mediaMetadata&&mediaMetadata.artist)||spotifyArtist||text("#owner #channel-name a")||text("ytd-channel-name a"),pageURL:location.href,thumbnailURL,duration:media&&Number.isFinite(media.duration)?media.duration:0,elapsed:media&&Number.isFinite(media.currentTime)?media.currentTime:0,isPlaying:media?!media.paused:false,volume:media?media.volume:1,hasVideo:!!media};return(!media?"N|":state.isPlaying?"P|":"I|")+JSON.stringify(state);})()
    """

    private nonisolated static func commandJavaScript(_ command: MediaCommand) -> String {
        switch command {
        case .playPause:
            return "(()=>{const b=document.querySelector('[data-testid=\"control-button-playpause\"]');if(location.hostname==='open.spotify.com'&&b){b.click();return true}const ms=[...document.querySelectorAll('video,audio')];const m=ms.find(x=>!x.paused&&!x.ended)||ms.find(x=>x.currentTime>0&&!x.ended)||ms[0];if(!m)return false;if(m.paused){m.play()}else{m.pause()}return true})()"
        case .seek(let seconds):
            return "(()=>{const ms=[...document.querySelectorAll('video,audio')];const m=ms.find(x=>!x.paused&&!x.ended)||ms.find(x=>x.currentTime>0&&!x.ended)||ms[0];if(!m)return false;m.currentTime=\(max(0, seconds));return true})()"
        case .setVolume(let value):
            return "(()=>{const ms=[...document.querySelectorAll('video,audio')];const m=ms.find(x=>!x.paused&&!x.ended)||ms.find(x=>x.currentTime>0&&!x.ended)||ms[0];if(!m)return false;m.volume=\(min(max(value, 0), 1));return true})()"
        case .previous:
            return "(()=>{const b=location.hostname==='open.spotify.com'?document.querySelector('[data-testid=\"control-button-skip-back\"]'):document.querySelector('.ytp-prev-button');if(!b)return false;b.click();return true})()"
        case .next:
            return "(()=>{const b=location.hostname==='open.spotify.com'?document.querySelector('[data-testid=\"control-button-skip-forward\"]'):document.querySelector('.ytp-next-button');if(!b)return false;b.click();return true})()"
        }
    }

    nonisolated static func resolvedThumbnailURL(
        pageURL: String,
        metadataURL: String,
        videoID reportedVideoID: String = ""
    ) -> String {
        guard let components = URLComponents(string: pageURL),
              let host = components.host?.lowercased() else { return metadataURL }

        let pathParts = components.path.split(separator: "/").map(String.init)
        let videoID: String?
        if !reportedVideoID.isEmpty {
            videoID = reportedVideoID
        } else if host == "youtu.be" || host.hasSuffix(".youtu.be") {
            videoID = pathParts.first
        } else if host == "youtube.com" || host.hasSuffix(".youtube.com") {
            videoID = components.queryItems?.first(where: { $0.name == "v" })?.value
                ?? (["shorts", "embed", "live"].contains(pathParts.first ?? "") ? pathParts.dropFirst().first : nil)
        } else {
            videoID = nil
        }

        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        if let videoID,
           !videoID.isEmpty,
           videoID.unicodeScalars.allSatisfy(allowed.contains) {
            return "https://i.ytimg.com/vi/\(videoID)/hqdefault.jpg"
        }
        return metadataURL
    }

    private func publish(_ snapshot: MediaSnapshot, thumbnailURL: String) {
        guard let url = URL(string: thumbnailURL), !thumbnailURL.isEmpty else {
            if activeArtworkURL != nil {
                artworkGeneration += 1
                artworkTask?.cancel()
                artworkTask = nil
                activeArtworkURL = nil
                pendingArtworkURL = nil
                latestArtworkSnapshot = nil
            }
            continuation.yield(snapshot)
            return
        }

        if activeArtworkURL != url {
            artworkGeneration += 1
            artworkTask?.cancel()
            artworkTask = nil
            activeArtworkURL = url
            pendingArtworkURL = nil
        }

        var identified = snapshot
        identified.artworkIdentifier = url.absoluteString
        latestArtworkSnapshot = identified

        if let data = artworkCache[url] {
            var cached = identified
            cached.artworkData = data
            continuation.yield(cached)
            return
        }

        continuation.yield(identified)
        guard pendingArtworkURL != url else { return }

        pendingArtworkURL = url
        let generation = artworkGeneration
        artworkTask = Task { [weak self] in
            guard let self else { return }
            do {
                let (data, response) = try await URLSession.shared.data(from: url)
                guard !Task.isCancelled,
                      generation == artworkGeneration,
                      activeArtworkURL == url,
                      data.count <= 10_000_000,
                      (response as? HTTPURLResponse)?.statusCode == 200,
                      NSImage(data: data) != nil else { return }
                if artworkCache.count >= 8 { artworkCache.remove(at: artworkCache.startIndex) }
                artworkCache[url] = data
                pendingArtworkURL = nil
                artworkTask = nil
                var enriched = latestArtworkSnapshot ?? identified
                enriched.artworkData = data
                continuation.yield(enriched)
            } catch {
                guard generation == artworkGeneration, activeArtworkURL == url else { return }
                pendingArtworkURL = nil
                artworkTask = nil
                logger.debug("Thumbnail unavailable: \(error.localizedDescription, privacy: .private)")
            }
        }
    }

    private func scheduleRefresh(afterNavigation: Bool) {
        scheduledRefreshTask?.cancel()
        scheduledRefreshTask = Task { [weak self] in
            let checkpoints = afterNavigation ? [140, 420, 900] : [140]
            var elapsed = 0
            for checkpoint in checkpoints {
                try? await Task.sleep(for: .milliseconds(checkpoint - elapsed))
                guard !Task.isCancelled, let self else { return }
                requestRefresh(force: true)
                elapsed = checkpoint
            }
        }
    }

    private func sendFallbackMediaKey(for command: MediaCommand) {
        let keyCode: Int
        switch command {
        case .playPause: keyCode = 16
        case .next: keyCode = 17
        case .previous: keyCode = 18
        case .seek, .setVolume: return
        }
        postMediaKey(keyCode, keyDown: true)
        postMediaKey(keyCode, keyDown: false)
    }

    private func postMediaKey(_ keyCode: Int, keyDown: Bool) {
        let state = keyDown ? 0xA : 0xB
        let event = NSEvent.otherEvent(
            with: .systemDefined,
            location: .zero,
            modifierFlags: NSEvent.ModifierFlags(rawValue: UInt(state << 8)),
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: 0,
            context: nil,
            subtype: 8,
            data1: (keyCode << 16) | (state << 8),
            data2: -1
        )
        event?.cgEvent?.post(tap: .cghidEventTap)
    }
}
