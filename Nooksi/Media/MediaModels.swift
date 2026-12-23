import AppKit
import Foundation

struct MediaCapabilities: OptionSet, Sendable {
    let rawValue: Int
    static let playPause = Self(rawValue: 1 << 0)
    static let previous = Self(rawValue: 1 << 1)
    static let next = Self(rawValue: 1 << 2)
    static let seek = Self(rawValue: 1 << 3)
    static let volume = Self(rawValue: 1 << 4)
}

enum MediaSourceSelection: String, CaseIterable, Sendable {
    case automatic
    case spotify
    case browser
}

enum MediaLaunchDestination: Sendable {
    case spotify
    case music

    var bundleIdentifier: String {
        switch self {
        case .spotify: "com.spotify.client"
        case .music: "com.apple.Music"
        }
    }

    var webURL: URL {
        switch self {
        case .spotify: URL(string: "https://open.spotify.com")!
        case .music: URL(string: "https://music.apple.com")!
        }
    }

    var installedSourceSelection: MediaSourceSelection {
        switch self {
        case .spotify: .spotify
        case .music: .automatic
        }
    }

    static func youtubeURL(query: String) -> URL {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return URL(string: "https://www.youtube.com")! }

        var components = URLComponents(string: "https://www.youtube.com/results")!
        components.queryItems = [URLQueryItem(name: "search_query", value: query)]
        return components.url!
    }
}

struct MediaSnapshot: Equatable, Sendable {
    var title = ""
    var artist = ""
    var source = ""
    var duration: TimeInterval = 0
    var elapsed: TimeInterval = 0
    var isPlaying = false
    var volume: Double?
    var artworkData: Data?
    /// Provider-owned identity for the current cover. The image data can arrive in a
    /// second snapshot, so the UI must not use the title alone as its cache key.
    var artworkIdentifier: String?
    var capabilities: MediaCapabilities = [.playPause]
    var observedAt = Date()

    static let empty = MediaSnapshot()
    var progress: Double { duration > 0 ? min(max(elapsed / duration, 0), 1) : 0 }

    func elapsed(at date: Date) -> TimeInterval {
        let current = elapsed + (isPlaying ? max(0, date.timeIntervalSince(observedAt)) : 0)
        return duration > 0 ? min(max(current, 0), duration) : max(current, 0)
    }

    var playbackIdentifier: String {
        [title, artist, source, String(Int(duration.rounded()))]
            .joined(separator: "\u{1F}")
    }
}

/// Keeps the presentation stable while players briefly drop their metadata,
/// for example between two videos. Paused media stays for as long as its player
/// reports it, so play is always one click away.
struct MediaSessionPresentation: Equatable, Sendable {
    enum Phase: Equatable, Sendable {
        case inactive
        case playing
        case paused(since: Date)
        case transitioning(until: Date)
        case metadataLost(until: Date)
    }

    static let metadataGraceInterval: TimeInterval = 4
    static let trackTransitionInterval: TimeInterval = 2.5
    private(set) var snapshot = MediaSnapshot.empty
    private(set) var phase = Phase.inactive

    var expirationDate: Date? {
        switch phase {
        case .transitioning(let until), .metadataLost(let until): until
        case .inactive, .playing, .paused: nil
        }
    }

    var pausedSince: Date? {
        if case .paused(let since) = phase { return since }
        return nil
    }

    mutating func receive(_ incoming: MediaSnapshot, now: Date = Date()) {
        if incoming.title.isEmpty {
            switch phase {
            case .inactive, .transitioning, .metadataLost: return
            case .playing, .paused: phase = .metadataLost(until: now.addingTimeInterval(Self.metadataGraceInterval))
            }
            return
        }
        // Right after "next", players repeat the old item as paused.
        if case .transitioning(let until) = phase, now < until, !incoming.isPlaying,
           incoming.playbackIdentifier == snapshot.playbackIdentifier { return }

        let isSameItem = incoming.playbackIdentifier == snapshot.playbackIdentifier
        snapshot = retainingPresentationMetadata(from: incoming)
        if incoming.isPlaying { phase = .playing }
        else if case .paused = phase, isSameItem { }
        else { phase = .paused(since: now) }
    }

    mutating func send(_ command: MediaCommand, now: Date = Date()) {
        guard !snapshot.title.isEmpty else { return }
        switch command {
        case .playPause:
            snapshot.elapsed = snapshot.elapsed(at: now)
            snapshot.isPlaying.toggle()
            snapshot.observedAt = now
            phase = snapshot.isPlaying ? .playing : .paused(since: now)
        case .previous, .next:
            phase = .transitioning(until: now.addingTimeInterval(Self.trackTransitionInterval))
        case .seek(let seconds):
            snapshot.elapsed = min(max(seconds, 0), max(snapshot.duration, 0))
            snapshot.observedAt = now
        case .setVolume(let value):
            snapshot.volume = min(max(value, 0), 1)
        }
    }

    mutating func expire(at now: Date = Date()) {
        switch phase {
        case .transitioning(let until) where now >= until:
            phase = snapshot.isPlaying ? .playing : .paused(since: now)
        case .metadataLost(let until) where now >= until:
            snapshot = .empty
            phase = .inactive
        default: break
        }
    }

    private func retainingPresentationMetadata(from incoming: MediaSnapshot) -> MediaSnapshot {
        guard incoming.title.localizedCaseInsensitiveCompare(snapshot.title) == .orderedSame,
              incoming.artist.isEmpty || snapshot.artist.isEmpty || incoming.artist == snapshot.artist else { return incoming }
        var merged = incoming
        if merged.artist.isEmpty { merged.artist = snapshot.artist }
        if merged.source.isEmpty { merged.source = snapshot.source }
        if merged.artworkData == nil {
            merged.artworkData = snapshot.artworkData
            merged.artworkIdentifier = snapshot.artworkIdentifier
        }
        return merged
    }
}

enum MediaTimeFormatter {
    static func string(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite else { return "0:00" }
        let total = max(0, Int(seconds.rounded(.down)))
        let hours = total / 3_600
        let minutes = (total % 3_600) / 60
        let remainingSeconds = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, remainingSeconds)
        }
        return String(format: "%d:%02d", minutes, remainingSeconds)
    }
}

enum MediaCommand: Sendable { case playPause, previous, next, seek(TimeInterval), setVolume(Double) }

extension MediaCommand {
    var capability: MediaCapabilities {
        switch self {
        case .playPause: .playPause
        case .previous: .previous
        case .next: .next
        case .seek: .seek
        case .setVolume: .volume
        }
    }

    var isNavigation: Bool {
        switch self {
        case .previous, .next: true
        case .playPause, .seek, .setVolume: false
        }
    }
}

@MainActor
protocol MediaProvider: AnyObject {
    var snapshots: AsyncStream<MediaSnapshot> { get }
    func start()
    func stop()
    func send(_ command: MediaCommand)
}
