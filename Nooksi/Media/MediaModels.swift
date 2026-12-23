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

    func progress(at date: Date) -> Double {
        guard duration > 0 else { return 0 }
        let current = elapsed + (isPlaying ? max(0, date.timeIntervalSince(observedAt)) : 0)
        return min(max(current / duration, 0), 1)
    }

    var playbackIdentifier: String {
        [title, artist, source, String(Int(duration.rounded()))]
            .joined(separator: "\u{1F}")
    }
}

/// Keeps the presentation stable while external players briefly drop or pause
/// their now-playing metadata. The provider snapshots remain untouched; only
/// the snapshot exposed to the UI is buffered here.
struct MediaSessionPresentation: Equatable, Sendable {
    enum Phase: Equatable, Sendable {
        case inactive
        case playing
        case transitioning(until: Date)
        case pausedGrace(until: Date)
    }

    static let pauseGraceInterval: TimeInterval = 15
    static let trackTransitionInterval: TimeInterval = 2.5
    private(set) var snapshot = MediaSnapshot.empty
    private(set) var phase = Phase.inactive

    var expirationDate: Date? {
        switch phase {
        case .transitioning(let until), .pausedGrace(let until): until
        case .inactive, .playing: nil
        }
    }

    mutating func receive(_ incoming: MediaSnapshot, now: Date = Date()) {
        if incoming.isPlaying, !incoming.title.isEmpty {
            snapshot = retainingPresentationMetadata(from: incoming)
            phase = .playing
            return
        }

        guard !snapshot.title.isEmpty else {
            // A player that was already paused when nooksi started is not an
            // active session and must not repeatedly reappear every refresh.
            snapshot = .empty
            phase = .inactive
            return
        }

        if case .transitioning(let until) = phase, now < until {
            guard !incoming.title.isEmpty,
                  incoming.playbackIdentifier != snapshot.playbackIdentifier else {
                return
            }
            snapshot = retainingPresentationMetadata(from: incoming)
            phase = .pausedGrace(until: now.addingTimeInterval(Self.pauseGraceInterval))
            return
        }

        if !incoming.title.isEmpty {
            let itemChanged = incoming.playbackIdentifier != snapshot.playbackIdentifier
            snapshot = retainingPresentationMetadata(from: incoming)
            if itemChanged {
                phase = .pausedGrace(until: now.addingTimeInterval(Self.pauseGraceInterval))
            } else if case .pausedGrace = phase {
                // Repeated paused snapshots must not extend the grace period.
            } else {
                phase = .pausedGrace(until: now.addingTimeInterval(Self.pauseGraceInterval))
            }
        } else if case .pausedGrace = phase {
            // A temporary metadata gap shares the already-running deadline.
        } else {
            snapshot.isPlaying = false
            snapshot.observedAt = now
            phase = .pausedGrace(until: now.addingTimeInterval(Self.pauseGraceInterval))
        }
    }

    mutating func send(_ command: MediaCommand, now: Date = Date()) {
        guard !snapshot.title.isEmpty else { return }
        switch command {
        case .playPause:
            snapshot.isPlaying.toggle()
            snapshot.observedAt = now
            phase = snapshot.isPlaying
                ? .playing
                : .pausedGrace(until: now.addingTimeInterval(Self.pauseGraceInterval))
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
            snapshot.isPlaying = false
            snapshot.observedAt = now
            phase = .pausedGrace(until: now.addingTimeInterval(Self.pauseGraceInterval))
        case .pausedGrace(let until) where now >= until:
            snapshot = .empty
            phase = .inactive
        case .inactive, .playing, .transitioning, .pausedGrace:
            break
        }
    }

    private func retainingPresentationMetadata(from incoming: MediaSnapshot) -> MediaSnapshot {
        guard incoming.title.localizedCaseInsensitiveCompare(snapshot.title) == .orderedSame else {
            return incoming
        }
        var merged = incoming
        if merged.artist.isEmpty { merged.artist = snapshot.artist }
        if merged.source.isEmpty { merged.source = snapshot.source }
        if merged.artworkData == nil { merged.artworkData = snapshot.artworkData }
        if merged.artworkIdentifier == nil { merged.artworkIdentifier = snapshot.artworkIdentifier }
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
