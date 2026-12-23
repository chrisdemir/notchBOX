import Foundation
import Testing
@testable import Nooksi

struct MediaSessionPresentationTests {
    private let start = Date(timeIntervalSinceReferenceDate: 100_000)

    @Test func mediaLaunchDestinationsExposeStableAppAndWebTargets() {
        #expect(MediaLaunchDestination.spotify.bundleIdentifier == "com.spotify.client")
        #expect(MediaLaunchDestination.spotify.webURL.absoluteString == "https://open.spotify.com")
        #expect(MediaLaunchDestination.spotify.installedSourceSelection == .spotify)
        #expect(MediaLaunchDestination.music.bundleIdentifier == "com.apple.Music")
        #expect(MediaLaunchDestination.music.webURL.absoluteString == "https://music.apple.com")
        #expect(MediaLaunchDestination.music.installedSourceSelection == .automatic)
    }

    @Test func youtubeSearchTrimsAndSafelyEncodesTheQuery() throws {
        let url = MediaLaunchDestination.youtubeURL(query: "  lo-fi & Café  ")
        let components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))

        #expect(components.scheme == "https")
        #expect(components.host == "www.youtube.com")
        #expect(components.path == "/results")
        #expect(components.queryItems == [URLQueryItem(name: "search_query", value: "lo-fi & Café")])
    }

    @Test func emptyYoutubeSearchOpensTheHomepage() {
        let url = MediaLaunchDestination.youtubeURL(query: "  \n ")
        #expect(url.absoluteString == "https://www.youtube.com")
    }

    @Test func skipKeepsLastTrackUntilTheNextTrackArrives() {
        var session = MediaSessionPresentation()
        let first = snapshot(title: "First", playing: true)
        let second = snapshot(title: "Second", playing: true)

        session.receive(first, now: start)
        session.send(.next, now: start.addingTimeInterval(1))
        session.receive(.empty, now: start.addingTimeInterval(1.1))

        #expect(session.snapshot.title == "First")
        #expect(session.snapshot.isPlaying)
        #expect(session.phase == .transitioning(
            until: start.addingTimeInterval(1 + MediaSessionPresentation.trackTransitionInterval)
        ))

        session.receive(second, now: start.addingTimeInterval(1.2))
        #expect(session.snapshot.title == "Second")
        #expect(session.phase == .playing)
    }

    @Test func pauseRemainsVisibleForFifteenSecondsWithoutExtendingOnRefresh() {
        var session = MediaSessionPresentation()
        let playing = snapshot(title: "Song", playing: true)
        let paused = snapshot(title: "Song", playing: false)
        let pausedAt = start.addingTimeInterval(1)
        let deadline = pausedAt.addingTimeInterval(MediaSessionPresentation.pauseGraceInterval)

        session.receive(playing, now: start)
        session.send(.playPause, now: pausedAt)
        session.receive(paused, now: start.addingTimeInterval(10))

        #expect(session.snapshot.title == "Song")
        #expect(!session.snapshot.isPlaying)
        #expect(session.expirationDate == deadline)

        session.expire(at: deadline.addingTimeInterval(-0.01))
        #expect(session.snapshot.title == "Song")
        session.expire(at: deadline)
        #expect(session.snapshot == .empty)
        #expect(session.phase == .inactive)
    }

    @Test func resumingWithinGraceCancelsExpiration() {
        var session = MediaSessionPresentation()
        session.receive(snapshot(title: "Song", playing: true), now: start)
        session.send(.playPause, now: start.addingTimeInterval(1))
        session.send(.playPause, now: start.addingTimeInterval(5))

        #expect(session.phase == .playing)
        #expect(session.expirationDate == nil)
        session.expire(at: start.addingTimeInterval(60))
        #expect(session.snapshot.title == "Song")
        #expect(session.snapshot.isPlaying)
    }

    @Test func repeatedNextCommandsReplaceTheOldTransitionDeadline() {
        var session = MediaSessionPresentation()
        session.receive(snapshot(title: "Song", playing: true), now: start)
        session.send(.next, now: start.addingTimeInterval(1))
        let firstDeadline = try! #require(session.expirationDate)
        session.send(.next, now: start.addingTimeInterval(2))
        let secondDeadline = try! #require(session.expirationDate)

        #expect(secondDeadline > firstDeadline)
        session.expire(at: firstDeadline)
        #expect(session.phase == .transitioning(until: secondDeadline))
        #expect(session.snapshot.title == "Song")
    }

    @Test func metadataLossAndClosedPlayerExpireAfterGrace() {
        var session = MediaSessionPresentation()
        session.receive(snapshot(title: "Song", playing: true), now: start)
        session.receive(.empty, now: start.addingTimeInterval(1))
        let deadline = try! #require(session.expirationDate)

        #expect(session.snapshot.title == "Song")
        #expect(!session.snapshot.isPlaying)
        session.expire(at: deadline)
        #expect(session.snapshot == .empty)

        session.receive(snapshot(title: "Song", playing: false), now: deadline.addingTimeInterval(1))
        #expect(session.snapshot == .empty)
        #expect(session.phase == .inactive)
    }

    private func snapshot(title: String, playing: Bool) -> MediaSnapshot {
        MediaSnapshot(
            title: title,
            artist: "Artist",
            source: "Spotify",
            duration: 180,
            elapsed: 30,
            isPlaying: playing,
            capabilities: [.playPause, .previous, .next, .seek]
        )
    }
}
