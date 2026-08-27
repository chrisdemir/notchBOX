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
