import AppKit
import Darwin
import Foundation
import OSLog

@MainActor
final class MediaRemoteProvider: MediaProvider {
    private typealias Register = @convention(c) (DispatchQueue) -> Void
    private typealias InfoCallback = @convention(block) (CFDictionary?) -> Void
    private typealias GetInfo = @convention(c) (DispatchQueue, @escaping InfoCallback) -> Void
    private typealias SendCommand = @convention(c) (Int, CFDictionary?) -> Bool

    private let continuation: AsyncStream<MediaSnapshot>.Continuation
    let snapshots: AsyncStream<MediaSnapshot>
    private var handle: UnsafeMutableRawPointer?
    private var getInfo: GetInfo?
    private var sendCommand: SendCommand?
    private var observers: [NSObjectProtocol] = []
    private let logger = Logger(subsystem: "com.chrisdemir.Nooksi", category: "MediaRemote")

    init() {
        var continuation: AsyncStream<MediaSnapshot>.Continuation!
        snapshots = AsyncStream { continuation = $0 }
        self.continuation = continuation
    }

    func start() {
        guard handle == nil else { return }
        let paths = [
            "/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote",
            "/System/Library/PrivateFrameworks/MediaRemote.framework/Versions/A/MediaRemote"
        ]
        handle = paths.lazy.compactMap { dlopen($0, RTLD_LAZY) }.first
        guard let handle else { logger.warning("MediaRemote is unavailable"); continuation.yield(.empty); return }
        if let symbol = dlsym(handle, "MRMediaRemoteRegisterForNowPlayingNotifications") {
            unsafeBitCast(symbol, to: Register.self)(.main)
        }
        if let symbol = dlsym(handle, "MRMediaRemoteGetNowPlayingInfo") { getInfo = unsafeBitCast(symbol, to: GetInfo.self) }
        if let symbol = dlsym(handle, "MRMediaRemoteSendCommand") { sendCommand = unsafeBitCast(symbol, to: SendCommand.self) }
        let center = NotificationCenter.default
        for name in ["kMRMediaRemoteNowPlayingInfoDidChangeNotification", "kMRMediaRemoteNowPlayingApplicationDidChangeNotification"] {
            observers.append(center.addObserver(forName: .init(name), object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    self?.refresh()
                }
            })
        }
        refresh()
    }

    func stop() {
        observers.forEach(NotificationCenter.default.removeObserver)
        observers.removeAll()
        getInfo = nil
        sendCommand = nil
        if let handle { dlclose(handle) }; handle = nil
    }

    func send(_ command: MediaCommand) {
        let code: Int
        var options: CFDictionary?
        switch command {
        case .playPause: code = 2
        case .next: code = 4
        case .previous: code = 5
        case .seek(let seconds):
            code = 24
            options = ["kMRMediaRemoteOptionPlaybackPosition": seconds] as CFDictionary
        case .setVolume:
            return
        }
        if sendCommand?(code, options) != true { logger.debug("MediaRemote rejected command \(code)") }
    }

    func refresh() {
        getInfo?(.main) { [weak self] dictionary in
            guard let dictionary else { self?.continuation.yield(.empty); return }
            let info = dictionary as NSDictionary
            func string(_ key: String) -> String { info[key] as? String ?? "" }
            func double(_ key: String) -> Double { (info[key] as? NSNumber)?.doubleValue ?? 0 }
            let source = Self.sourceDisplayName(
                metadata: [
                    string("kMRMediaRemoteNowPlayingInfoClientBundleIdentifier"),
                    string("kMRMediaRemoteNowPlayingInfoApplicationBundleIdentifier"),
                    string("kMRMediaRemoteNowPlayingInfoServiceIdentifier"),
                    string("kMRMediaRemoteNowPlayingInfoBrandIdentifier"),
                    string("kMRMediaRemoteNowPlayingInfoAssetURL"),
                    string("kMRMediaRemoteNowPlayingInfoExternalContentIdentifier")
                ],
                frontmostBundleIdentifier: NSWorkspace.shared.frontmostApplication?.bundleIdentifier,
                runningBundleIdentifiers: NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier)
            )
            let title = string("kMRMediaRemoteNowPlayingInfoTitle")
            let artist = string("kMRMediaRemoteNowPlayingInfoArtist")
            let artworkData = info["kMRMediaRemoteNowPlayingInfoArtworkData"] as? Data
            let remoteArtworkIdentifier = [
                string("kMRMediaRemoteNowPlayingInfoExternalContentIdentifier"),
                string("kMRMediaRemoteNowPlayingInfoAssetURL")
            ].first(where: { !$0.isEmpty }) ?? [title, artist].joined(separator: "\u{1F}")
            let snapshot = MediaSnapshot(
                title: title,
                artist: artist,
                source: source,
                duration: double("kMRMediaRemoteNowPlayingInfoDuration"),
                elapsed: double("kMRMediaRemoteNowPlayingInfoElapsedTime"),
                isPlaying: double("kMRMediaRemoteNowPlayingInfoPlaybackRate") > 0,
                artworkData: artworkData,
                artworkIdentifier: remoteArtworkIdentifier,
                capabilities: [.playPause, .previous, .next, .seek]
            )
            self?.continuation.yield(snapshot)
        }
    }

    nonisolated static func sourceDisplayName(applicationName: String, bundleIdentifier: String) -> String {
        if !applicationName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return applicationName
        }
        let knownApplications = [
            "com.apple.Safari": "Safari",
            "com.google.Chrome": "Google Chrome",
            "com.google.Chrome.canary": "Google Chrome Canary",
            "com.brave.Browser": "Brave",
            "com.microsoft.edgemac": "Microsoft Edge",
            "org.mozilla.firefox": "Firefox",
            "company.thebrowser.Browser": "Arc",
            "company.thebrowser.dia": "Dia",
            "com.apple.Music": "Apple Music",
            "com.spotify.client": "Spotify"
        ]
        return knownApplications[bundleIdentifier] ?? bundleIdentifier
    }

    nonisolated static func sourceDisplayName(
        metadata: [String],
        frontmostBundleIdentifier: String?,
        runningBundleIdentifiers: [String]
    ) -> String {
        let values = metadata.filter { !$0.isEmpty }
        let joined = values.joined(separator: " ").lowercased()
        let service: String?
        if joined.contains("youtube") || joined.contains("youtu.be") {
            service = "YouTube"
        } else if joined.contains("spotify") {
            service = "Spotify"
        } else if joined.contains("suno.com") {
            service = "Suno"
        } else if joined.contains("tiktok.com") {
            service = "TikTok"
        } else if joined.contains("music.apple") || joined.contains("applemusic") {
            service = "Apple Music"
        } else {
            service = nil
        }

        let knownBrowsers = [
            "com.apple.Safari": "Safari",
            "com.google.Chrome": "Google Chrome",
            "com.google.Chrome.canary": "Google Chrome Canary",
            "com.brave.Browser": "Brave",
            "com.microsoft.edgemac": "Microsoft Edge",
            "org.mozilla.firefox": "Firefox",
            "company.thebrowser.Browser": "Arc",
            "company.thebrowser.dia": "Dia"
        ]
        let metadataBrowser = values.lazy.compactMap { knownBrowsers[$0] }.first
        let frontmostBrowser = frontmostBundleIdentifier.flatMap { knownBrowsers[$0] }
        let runningBrowsers = Set(runningBundleIdentifiers.compactMap { knownBrowsers[$0] })
        let browser = metadataBrowser ?? frontmostBrowser ?? (runningBrowsers.count == 1 ? runningBrowsers.first : nil)

        if let service, let browser { return "\(service) · \(browser)" }
        if let service { return service }
        if let browser { return browser }

        if let identifier = values.first(where: { $0.contains(".") && !$0.contains("://") }) {
            return sourceDisplayName(applicationName: "", bundleIdentifier: identifier)
        }
        return ""
    }
}
