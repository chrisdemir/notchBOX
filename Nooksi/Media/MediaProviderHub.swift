import AppKit
import Foundation

@MainActor
final class MediaProviderHub {
    enum ActiveProvider {
        case primary, browser, fallback
    }

    /// The system-wide source. While it works, browsers are never scripted.
    private let primary = SystemMediaBridge()
    private let browser = BrowserMediaProvider()
    private let fallback = AppleScriptMediaProvider()
    private var tasks: [Task<Void, Never>] = []
    var onSnapshot: ((MediaSnapshot) -> Void)?
    private var primarySnapshot = MediaSnapshot.empty
    private var browserSnapshot = MediaSnapshot.empty
    private var fallbackSnapshot = MediaSnapshot.empty
    private var activeProvider: ActiveProvider = .fallback
    private var isScriptingBrowsers = false
    private let sourceSelection = MediaSourceSelection.automatic
    private var publishedSnapshot = MediaSnapshot.empty
    private var activationObserver: NSObjectProtocol?

    func start() {
        primary.onUnavailable = { [weak self] in self?.startBrowserScripting() }
        primary.start(); fallback.start()
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if self.isScriptingBrowsers { self.browser.refreshImmediately() }
                self.fallback.refresh(force: true)
                self.publishBestSnapshot()
            }
        }
        tasks.append(Task { [weak self] in
            guard let self else { return }
            for await snapshot in primary.snapshots {
                let needsBrowserReconciliation = Self.hasDirectBrowserControl(browserSnapshot)
                    && !snapshot.title.isEmpty
                    && snapshot.playbackIdentifier != primarySnapshot.playbackIdentifier
                    && Self.isBrowserHosted(snapshot)
                self.primarySnapshot = snapshot
                self.publishBestSnapshot()
                if needsBrowserReconciliation { self.browser.refreshImmediately() }
            }
        })
        tasks.append(Task { [weak self] in
            guard let self else { return }
            for await snapshot in browser.snapshots {
                self.browserSnapshot = snapshot
                self.publishBestSnapshot()
            }
        })
        tasks.append(Task { [weak self] in
            guard let self else { return }
            for await snapshot in fallback.snapshots {
                self.fallbackSnapshot = snapshot
                self.publishBestSnapshot()
            }
        })
    }

    private func startBrowserScripting() {
        guard !isScriptingBrowsers else { return }
        isScriptingBrowsers = true
        browser.start()
    }

    func refresh() {
        // The bridge reports every change by itself; polling is only needed
        // for the scripted fallbacks.
        if isScriptingBrowsers { browser.refresh() }
        // The fallback returns immediately while its notification-backed
        // session is current, but also notices when Spotify launches or quits.
        fallback.refresh()
    }

    func cancelPendingRefresh() {
        browser.cancelPendingRefresh()
    }

    func stop() {
        tasks.forEach { $0.cancel() }
        tasks.removeAll()
        primary.stop(); browser.stop(); fallback.stop()
        isScriptingBrowsers = false
        if let activationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(activationObserver)
            self.activationObserver = nil
        }
    }

    func send(_ command: MediaCommand) {
        switch activeProvider {
        case .primary: primary.send(command)
        case .browser: browser.send(command)
        case .fallback: fallback.send(command)
        }
    }

    private func publishBestSnapshot() {
        let frontmostBundleIdentifier = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        activeProvider = !isScriptingBrowsers ? Self.bridgedProvider(system: primarySnapshot, player: fallbackSnapshot) : Self.selectedProvider(
            selection: sourceSelection,
            primary: primarySnapshot,
            browser: browserSnapshot,
            fallback: fallbackSnapshot,
            current: publishedSnapshot,
            frontmostBundleIdentifier: frontmostBundleIdentifier
        )
        let snapshot = Self.mergedSnapshot(
            provider: activeProvider,
            primary: primarySnapshot,
            browser: browserSnapshot,
            fallback: fallbackSnapshot
        )
        publishedSnapshot = snapshot
        onSnapshot?(snapshot)
    }

    /// With the system bridge, macOS already knows what is playing. Spotify and
    /// Music only fill in when they are open but not registered, usually paused.
    nonisolated static func bridgedProvider(system: MediaSnapshot, player: MediaSnapshot) -> ActiveProvider {
        if system.title.isEmpty { return .fallback }
        return player.isPlaying && !system.isPlaying ? .fallback : .primary
    }

    nonisolated static func preferredSnapshot(
        primary: MediaSnapshot,
        browser: MediaSnapshot,
        fallback: MediaSnapshot,
        frontmostBundleIdentifier: String? = nil,
        selection: MediaSourceSelection = .automatic,
        current: MediaSnapshot = .empty
    ) -> MediaSnapshot {
        let provider = selectedProvider(
            selection: selection,
            primary: primary,
            browser: browser,
            fallback: fallback,
            current: current,
            frontmostBundleIdentifier: frontmostBundleIdentifier
        )
        return mergedSnapshot(provider: provider, primary: primary, browser: browser, fallback: fallback)
    }

    private nonisolated static func preferredProvider(
        primary: MediaSnapshot,
        browser: MediaSnapshot,
        fallback: MediaSnapshot,
        frontmostBundleIdentifier: String?
    ) -> ActiveProvider {
        let primaryIsSpotify = isSpotify(primary)
        let browserIsSpotify = isSpotify(browser)
        let fallbackIsSpotify = isSpotify(fallback)
        let browserHasControl = hasDirectBrowserControl(browser)

        // Native Spotify's scripting state is authoritative for whether Spotify
        // is really playing. It also provides direct seek and volume control.
        if fallbackIsSpotify, fallback.isPlaying { return .fallback }
        if primaryIsSpotify, !fallbackIsSpotify, primary.isPlaying {
            if isBrowserHosted(primary), browserIsSpotify, browserHasControl { return .browser }
            return .primary
        }

        // A foreground paused Spotify player is still intentionally selected;
        // changing to a playing browser immediately hands control to that browser.
        if fallbackIsSpotify,
           frontmostBundleIdentifier == "com.spotify.client" {
            return .fallback
        }
        if isBrowserHosted(primary), browserHasControl, sameItem(primary, browser),
           primary.isPlaying || browser.isPlaying { return .browser }

        // MediaRemote can retain an old paused browser item. A playing or
        // foreground native Spotify session must be allowed to replace it.
        if browserHasControl, browser.isPlaying { return .browser }
        if primaryIsSpotify { return .primary }
        if fallbackIsSpotify, primary.title.isEmpty {
            return .fallback
        }
        if browserHasControl { return .browser }
        if !primary.title.isEmpty { return .primary }
        if !browser.title.isEmpty { return .browser }
        return .fallback
    }

    private nonisolated static func selectedProvider(
        selection: MediaSourceSelection,
        primary: MediaSnapshot,
        browser: MediaSnapshot,
        fallback: MediaSnapshot,
        current: MediaSnapshot,
        frontmostBundleIdentifier: String?
    ) -> ActiveProvider {
        switch selection {
        case .spotify:
            if isSpotify(fallback), !fallback.title.isEmpty { return .fallback }
            if isSpotify(primary), !primary.title.isEmpty { return .primary }
            return .fallback
        case .browser:
            if !browser.title.isEmpty { return .browser }
            if isBrowserHosted(primary), !primary.title.isEmpty { return .primary }
            return .browser
        case .automatic:
            // Pausing a browser is not a request to leave it. Preserve the
            // current browser player until another source really starts or the
            // user deliberately activates Spotify.
            if isBrowserHosted(current),
               !browser.title.isEmpty,
               sameItem(current, browser),
               !fallback.isPlaying,
               frontmostBundleIdentifier != "com.spotify.client" {
                return .browser
            }
            return preferredProvider(
                primary: primary,
                browser: browser,
                fallback: fallback,
                frontmostBundleIdentifier: frontmostBundleIdentifier
            )
        }
    }

    private nonisolated static func mergedSnapshot(
        provider: ActiveProvider,
        primary: MediaSnapshot,
        browser: MediaSnapshot,
        fallback: MediaSnapshot
    ) -> MediaSnapshot {
        var selected: MediaSnapshot
        switch provider {
        case .primary: selected = primary
        case .browser: selected = browser
        case .fallback: selected = fallback
        }

        guard selected.artworkData == nil else { return selected }
        for candidate in [primary, browser, fallback]
        where candidate.artworkData != nil && sameItem(selected, candidate) {
            selected.artworkData = candidate.artworkData
            selected.artworkIdentifier = candidate.artworkIdentifier
            break
        }
        return selected
    }

    private nonisolated static func sameItem(_ lhs: MediaSnapshot, _ rhs: MediaSnapshot) -> Bool {
        guard !lhs.title.isEmpty, !rhs.title.isEmpty else { return false }
        return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedSame
            && (lhs.artist.isEmpty || rhs.artist.isEmpty
                || lhs.artist.localizedCaseInsensitiveCompare(rhs.artist) == .orderedSame)
    }

    private nonisolated static func hasDirectBrowserControl(_ snapshot: MediaSnapshot) -> Bool {
        !snapshot.title.isEmpty
            && snapshot.capabilities.contains(.seek)
            && snapshot.capabilities.contains(.volume)
    }

    private nonisolated static func isSpotify(_ snapshot: MediaSnapshot) -> Bool {
        snapshot.source.localizedCaseInsensitiveContains("Spotify")
    }

    private nonisolated static func isBrowserHosted(_ snapshot: MediaSnapshot) -> Bool {
        let source = snapshot.source.lowercased()
        return source.contains(" · ")
            || ["safari", "chrome", "brave", "edge", "arc", "dia", "firefox"].contains {
                source.contains($0)
            }
    }
}
