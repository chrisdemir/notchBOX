import AppKit
import Foundation

@MainActor
final class MediaProviderHub {
    private enum ActiveProvider {
        case primary, browser, fallback
    }

    private let primary = MediaRemoteProvider()
    private let browser = BrowserMediaProvider()
    private let fallback = AppleScriptMediaProvider()
    private var tasks: [Task<Void, Never>] = []
    var onSnapshot: ((MediaSnapshot) -> Void)?
    private var primarySnapshot = MediaSnapshot.empty
    private var browserSnapshot = MediaSnapshot.empty
    private var fallbackSnapshot = MediaSnapshot.empty
    private var activeProvider: ActiveProvider = .fallback

    func start() {
        primary.start(); browser.start(); fallback.start()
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

    func refresh() {
        primary.refresh()
        browser.refresh()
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
    }

    func send(_ command: MediaCommand) {
        switch activeProvider {
        case .primary: primary.send(command)
        case .browser: browser.send(command)
        case .fallback: fallback.send(command)
        }
    }

    private func publishBestSnapshot() {
        activeProvider = Self.preferredProvider(
            primary: primarySnapshot,
            browser: browserSnapshot,
            fallback: fallbackSnapshot,
            frontmostBundleIdentifier: NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        )
        switch activeProvider {
        case .primary: onSnapshot?(primarySnapshot)
        case .browser: onSnapshot?(browserSnapshot)
        case .fallback: onSnapshot?(fallbackSnapshot)
        }
    }

    nonisolated static func preferredSnapshot(
        primary: MediaSnapshot,
        browser: MediaSnapshot,
        fallback: MediaSnapshot,
        frontmostBundleIdentifier: String? = nil
    ) -> MediaSnapshot {
        switch preferredProvider(
            primary: primary,
            browser: browser,
            fallback: fallback,
            frontmostBundleIdentifier: frontmostBundleIdentifier
        ) {
        case .primary: primary
        case .browser: browser
        case .fallback: fallback
        }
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

        // MediaRemote is the most reliable arbiter between simultaneously open
        // players. For Spotify Web we keep the browser provider because it adds
        // direct seek and volume control; native Spotify stays on MediaRemote.
        if primaryIsSpotify {
            if isBrowserHosted(primary), browserIsSpotify, browserHasControl { return .browser }
            return .primary
        }
        if fallbackIsSpotify, fallback.isPlaying { return .fallback }
        if isYouTube(primary), isYouTube(browser), browserHasControl,
           primary.isPlaying || browser.isPlaying { return .browser }

        // MediaRemote can retain an old paused browser item. A playing or
        // foreground native Spotify session must be allowed to replace it.
        if fallbackIsSpotify,
           primary.title.isEmpty || frontmostBundleIdentifier == "com.spotify.client" {
            return .fallback
        }
        if browserHasControl { return .browser }
        if !primary.title.isEmpty { return .primary }
        if !browser.title.isEmpty { return .browser }
        return .fallback
    }

    private nonisolated static func hasDirectBrowserControl(_ snapshot: MediaSnapshot) -> Bool {
        !snapshot.title.isEmpty
            && snapshot.capabilities.contains(.seek)
            && snapshot.capabilities.contains(.volume)
    }

    private nonisolated static func isSpotify(_ snapshot: MediaSnapshot) -> Bool {
        snapshot.source.localizedCaseInsensitiveContains("Spotify")
    }

    private nonisolated static func isYouTube(_ snapshot: MediaSnapshot) -> Bool {
        snapshot.source.localizedCaseInsensitiveContains("YouTube")
    }

    private nonisolated static func isBrowserHosted(_ snapshot: MediaSnapshot) -> Bool {
        let source = snapshot.source.lowercased()
        return source.contains(" · ")
            || ["safari", "chrome", "brave", "edge", "arc", "dia", "firefox"].contains {
                source.contains($0)
            }
    }
}
