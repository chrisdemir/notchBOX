import Foundation
import Testing
@testable import Nooksi

struct NotchStateReducerTests {
    @Test func outgoingFileDragKeepsHoverShelfAliveUntilSessionEnds() {
        var reducer = NotchStateReducer(selectedModule: .shelf)
        _ = reducer.reduce(.hoverChanged(true))
        _ = reducer.reduce(.hoverDelayElapsed)
        _ = reducer.reduce(.interactionChanged(true))
        #expect(reducer.reduce(.hoverChanged(false)) == .expanded(.shelf))
        #expect(!reducer.canCloseAutomatically)
        #expect(reducer.reduce(.interactionChanged(false)) == .idle)
    }

    @Test func explicitModuleClickSurvivesResizeHoverExit() {
        for module in NotchModule.allCases {
            var reducer = NotchStateReducer(useCompactOnHover: true)
            _ = reducer.reduce(.hoverChanged(true))
            _ = reducer.reduce(.hoverDelayElapsed)
            #expect(reducer.reduce(.openExpanded(module)) == .expanded(module))
            #expect(reducer.reduce(.hoverChanged(false)) == .expanded(module))
            #expect(reducer.reduce(.outsideClicked) == .idle)
        }
    }

    @Test func explicitModuleSwitchDoesNotRequireHoverEvent() {
        var reducer = NotchStateReducer()
        for module in NotchModule.allCases {
            #expect(reducer.reduce(.openExpanded(module)) == .expanded(module))
            #expect(reducer.selectedModule == module)
        }
    }

    @Test func hoverOpensOnlyAfterDelay() {
        var reducer = NotchStateReducer(useCompactOnHover: true)
        #expect(reducer.reduce(.hoverChanged(true)) == .idle)
        #expect(reducer.reduce(.hoverDelayElapsed) == .compact(.shelf))
        #expect(reducer.reduce(.hoverChanged(false)) == .idle)
    }

    @Test func hoverSkipsCompactViewByDefaultSetting() {
        var reducer = NotchStateReducer()
        _ = reducer.reduce(.mediaAvailabilityChanged(true))
        _ = reducer.reduce(.hoverChanged(true))
        #expect(reducer.reduce(.hoverDelayElapsed) == .expanded(.media))
    }

    @Test func hoverExpandedViewClosesWhenPointerLeaves() {
        var reducer = NotchStateReducer()
        _ = reducer.reduce(.mediaAvailabilityChanged(true))
        _ = reducer.reduce(.hoverChanged(true))
        #expect(reducer.reduce(.hoverDelayElapsed) == .expanded(.media))
        #expect(reducer.reduce(.hoverChanged(false)) == .idle)
    }

    @Test func pinKeepsHoverExpandedViewOpenAfterPointerLeaves() {
        var reducer = NotchStateReducer()
        _ = reducer.reduce(.hoverChanged(true))
        _ = reducer.reduce(.hoverDelayElapsed)
        _ = reducer.reduce(.pinToggled)
        #expect(reducer.reduce(.hoverChanged(false)) == .expanded(.shelf))
        #expect(reducer.reduce(.autoClose) == .expanded(.shelf))
    }

    @Test func hoverExpandedViewClosesWhenInteractionEndsOutside() {
        var reducer = NotchStateReducer()
        _ = reducer.reduce(.hoverChanged(true))
        _ = reducer.reduce(.hoverDelayElapsed)
        _ = reducer.reduce(.interactionChanged(true))
        #expect(reducer.reduce(.hoverChanged(false)) == .expanded(.shelf))
        #expect(reducer.reduce(.interactionChanged(false)) == .idle)
    }

    @Test func recoveredMouseUpClosesHoverPresentationAfterTrackingExit() {
        var reducer = NotchStateReducer()
        _ = reducer.reduce(.hoverChanged(true))
        _ = reducer.reduce(.hoverDelayElapsed)
        _ = reducer.reduce(.interactionChanged(true))

        #expect(reducer.reduce(.hoverChanged(false)) == .expanded(.shelf))
        #expect(reducer.reduce(.interactionChanged(false)) == .idle)
        #expect(reducer.canCloseAutomatically)
    }

    @Test func activityPopoverKeepsHoverPresentationOpenOutsideMainPanel() {
        var reducer = NotchStateReducer()
        _ = reducer.reduce(.hoverChanged(true))
        _ = reducer.reduce(.hoverDelayElapsed)
        _ = reducer.reduce(.auxiliarySurfaceChanged(true))

        #expect(reducer.reduce(.hoverChanged(false)) == .expanded(.shelf))
        #expect(reducer.reduce(.outsideClicked) == .expanded(.shelf))
        #expect(reducer.reduce(.auxiliarySurfaceChanged(false)) == .idle)
    }

    @Test func delayedHoverDoesNotReplaceManualOpening() {
        var reducer = NotchStateReducer()
        _ = reducer.reduce(.hoverChanged(true))
        #expect(reducer.reduce(.clicked) == .expanded(.media))
        #expect(reducer.reduce(.hoverDelayElapsed) == .expanded(.media))
        #expect(reducer.reduce(.hoverChanged(false)) == .expanded(.media))
    }

    @Test func passiveMediaActivityNeverChangesPresentationState() {
        var reducer = NotchStateReducer()
        _ = reducer.reduce(.mediaAvailabilityChanged(true))
        _ = reducer.reduce(.hoverChanged(true))
        let activity = ActivityDescriptor.media(title: "Next Track", subtitle: "", isPlaying: true, progress: nil)
        #expect(reducer.reduce(.activity(activity)) == .idle)

        _ = reducer.reduce(.clicked)
        #expect(reducer.reduce(.activity(activity)) == .expanded(.media))
    }

    @Test func systemVolumeActivityNeverChangesPresentationState() {
        var reducer = NotchStateReducer()
        #expect(reducer.reduce(.activity(.system(kind: .volume, value: 0.5))) == .idle)
        #expect(reducer.reduce(.activity(.system(kind: .mute, value: 0))) == .idle)

        _ = reducer.reduce(.clicked)
        #expect(reducer.reduce(.activity(.system(kind: .volume, value: 0.8))) == .expanded(.media))
        #expect(reducer.reduce(.activity(.system(kind: .mute, value: 1))) == .expanded(.media))
    }

    @Test func mediaRefreshPreservesIdleCompactAndExpandedPresentation() {
        var idle = NotchStateReducer()
        #expect(idle.reduce(.mediaAvailabilityChanged(true)) == .idle)

        var compact = NotchStateReducer(useCompactOnHover: true)
        _ = compact.reduce(.mediaAvailabilityChanged(true))
        _ = compact.reduce(.hoverChanged(true))
        #expect(compact.reduce(.hoverDelayElapsed) == .compact(.media))
        #expect(compact.reduce(.mediaAvailabilityChanged(true)) == .compact(.media))

        var expanded = NotchStateReducer()
        _ = expanded.reduce(.openExpanded(.media))
        #expect(expanded.reduce(.mediaAvailabilityChanged(true)) == .expanded(.media))
    }

    @Test func cancelledDragRestoresExpandedHoverWhenCompactIsSkipped() {
        var reducer = NotchStateReducer()
        _ = reducer.reduce(.hoverChanged(true))
        #expect(reducer.reduce(.dragChanged(true)) == .compact(.shelf))
        #expect(reducer.reduce(.dragChanged(false)) == .expanded(.shelf))
    }

    @Test func clickTogglesExpandedState() {
        var reducer = NotchStateReducer()
        #expect(reducer.reduce(.clicked) == .expanded(.media))
        #expect(reducer.reduce(.clicked) == .idle)
    }

    @Test func dragHasPriorityOverActivities() {
        var reducer = NotchStateReducer()
        #expect(reducer.reduce(.dragChanged(true)) == .compact(.shelf))
        let activity = ActivityDescriptor.system(kind: .volume, value: 0.5)
        #expect(reducer.reduce(.activity(activity)) == .compact(.shelf))
        #expect(reducer.reduce(.dragExpansionElapsed) == .expanded(.shelf))
    }

    @Test func repeatedDragUpdatesKeepExpandedShelfOpen() {
        var reducer = NotchStateReducer()
        _ = reducer.reduce(.dragChanged(true))
        #expect(reducer.reduce(.dragExpansionElapsed) == .expanded(.shelf))
        #expect(reducer.reduce(.dragChanged(true)) == .expanded(.shelf))
        #expect(reducer.isDragging)
    }

    @Test func fileDragImmediatelyOverridesExpandedMediaWithShelf() {
        var reducer = NotchStateReducer()
        _ = reducer.reduce(.mediaAvailabilityChanged(true))
        _ = reducer.reduce(.hoverChanged(true))
        _ = reducer.reduce(.hoverDelayElapsed)
        #expect(reducer.reduce(.dragChanged(true)) == .compact(.shelf))
        #expect(reducer.reduce(.mediaAvailabilityChanged(true)) == .compact(.shelf))
        #expect(reducer.reduce(.dragExpansionElapsed) == .expanded(.shelf))
    }

    @Test func cancelledDragOutsideDoesNotRestoreHoverExpandedView() {
        var reducer = NotchStateReducer()
        _ = reducer.reduce(.hoverChanged(true))
        _ = reducer.reduce(.hoverDelayElapsed)
        _ = reducer.reduce(.dragChanged(true))
        _ = reducer.reduce(.hoverChanged(false))
        #expect(reducer.reduce(.dragChanged(false)) == .idle)
    }

    @Test func droppedFilesCreateGlance() {
        var reducer = NotchStateReducer()
        let state = reducer.reduce(.filesDropped(3))
        guard case .glance(let activity) = state else { Issue.record("Expected glance"); return }
        #expect(activity.kind == .shelf)
        #expect(activity.title == "3 Dateien abgelegt")
    }

    @Test func browserMediaSourcesHaveReadableNames() {
        #expect(MediaRemoteProvider.sourceDisplayName(applicationName: "", bundleIdentifier: "com.apple.Safari") == "Safari")
        #expect(MediaRemoteProvider.sourceDisplayName(applicationName: "", bundleIdentifier: "com.google.Chrome") == "Google Chrome")
        #expect(MediaRemoteProvider.sourceDisplayName(applicationName: "Brave Browser", bundleIdentifier: "com.brave.Browser") == "Brave Browser")
    }

    @Test func browserDiscoveryChecksAllRunningBrowsers() {
        let browsers = BrowserMediaProvider.availableBrowsers(
            frontmostBundleIdentifier: "com.chrisdemir.Nooksi",
            runningBundleIdentifiers: ["com.apple.Safari", "com.google.Chrome"]
        )

        #expect(browsers.map(\.displayName) == ["Safari", "Google Chrome"])
    }

    @Test func browserDiscoveryPrioritizesTheFrontmostBrowser() {
        let browsers = BrowserMediaProvider.availableBrowsers(
            frontmostBundleIdentifier: "com.google.Chrome",
            runningBundleIdentifiers: ["com.apple.Safari", "com.google.Chrome"]
        )

        #expect(browsers.map(\.displayName) == ["Google Chrome", "Safari"])
    }

    @Test func youtubeSourceUsesMediaMetadataAndBrowser() {
        let source = MediaRemoteProvider.sourceDisplayName(
            metadata: ["https://www.youtube.com/watch?v=example"],
            frontmostBundleIdentifier: "com.apple.Safari",
            runningBundleIdentifiers: ["com.apple.Safari", "com.google.Chrome"]
        )
        #expect(source == "YouTube · Safari")
    }

    @Test func otherWebServicesUseMediaMetadataAndBrowser() {
        let suno = MediaRemoteProvider.sourceDisplayName(
            metadata: ["https://suno.com/song/example"],
            frontmostBundleIdentifier: "com.google.Chrome",
            runningBundleIdentifiers: ["com.google.Chrome"]
        )
        let tiktok = MediaRemoteProvider.sourceDisplayName(
            metadata: ["https://www.tiktok.com/@creator/video/example"],
            frontmostBundleIdentifier: "com.apple.Safari",
            runningBundleIdentifiers: ["com.apple.Safari"]
        )

        #expect(suno == "Suno · Google Chrome")
        #expect(tiktok == "TikTok · Safari")
    }

    @Test func sourceResolverDoesNotGuessBetweenMultipleBackgroundBrowsers() {
        let source = MediaRemoteProvider.sourceDisplayName(
            metadata: [],
            frontmostBundleIdentifier: "com.chrisdemir.Nooksi",
            runningBundleIdentifiers: ["com.apple.Safari", "com.google.Chrome"]
        )
        #expect(source.isEmpty)
    }

    @Test func browserFallbackRecognizesYouTubeTabs() {
        let snapshot = BrowserMediaProvider.snapshot(
            title: "Ein Beispielvideo - YouTube",
            url: "https://www.youtube.com/watch?v=example",
            browserName: "Safari"
        )
        #expect(snapshot?.title == "Ein Beispielvideo")
        #expect(snapshot?.source == "YouTube · Safari")
        #expect(snapshot?.capabilities == [.playPause, .previous, .next])
    }

    @Test func browserFallbackRecognizesMediaAcrossWebsites() {
        let suno = BrowserMediaProvider.snapshot(
            title: "My Song | Suno",
            url: "https://suno.com/song/example",
            browserName: "Google Chrome"
        )
        let tiktok = BrowserMediaProvider.snapshot(
            title: "Creator on TikTok | TikTok",
            url: "https://www.tiktok.com/@creator/video/example",
            browserName: "Safari"
        )
        let generic = BrowserMediaProvider.snapshot(
            title: "Live radio",
            url: "https://radio.example.com/listen",
            browserName: "Safari"
        )

        #expect(suno?.title == "My Song")
        #expect(suno?.source == "Suno · Google Chrome")
        #expect(tiktok?.title == "Creator on TikTok")
        #expect(tiktok?.source == "TikTok · Safari")
        #expect(generic?.title == "Live radio")
        #expect(generic?.source == "Browser · Safari")
        #expect(BrowserMediaProvider.snapshot(
            title: "Settings",
            url: "chrome://settings",
            browserName: "Google Chrome"
        ) == nil)
    }

    @Test func browserFallbackRecognizesSpotifyWebPlayer() {
        let snapshot = BrowserMediaProvider.snapshot(
            title: "Midnight City | Spotify",
            url: "https://open.spotify.com/track/example",
            browserName: "Safari"
        )
        #expect(snapshot?.title == "Midnight City")
        #expect(snapshot?.source == "Spotify · Safari")
        #expect(snapshot?.capabilities == [.playPause, .previous, .next])
    }

    @Test func nativeSpotifyIsNotHiddenByStaleYouTubeBrowserState() {
        let primary = MediaSnapshot(
            title: "Spotify Track",
            artist: "Artist",
            source: "Spotify",
            isPlaying: true,
            capabilities: [.playPause, .previous, .next, .seek]
        )
        let browser = MediaSnapshot(
            title: "Old YouTube Video",
            source: "YouTube · Safari",
            isPlaying: true,
            volume: 0.5,
            capabilities: [.playPause, .previous, .next, .seek, .volume]
        )
        let selected = MediaProviderHub.preferredSnapshot(
            primary: primary,
            browser: browser,
            fallback: .empty
        )
        #expect(selected.title == "Spotify Track")
        #expect(selected.source == "Spotify")
    }

    @Test func manualBrowserSelectionAcceptsNonYouTubeMedia() {
        let suno = MediaSnapshot(
            title: "Generated Song",
            source: "Suno · Safari",
            isPlaying: false,
            volume: 0.5,
            capabilities: [.playPause, .seek, .volume]
        )
        let spotify = MediaSnapshot(
            title: "Spotify Track",
            source: "Spotify",
            isPlaying: true,
            capabilities: [.playPause, .seek]
        )

        let selected = MediaProviderHub.preferredSnapshot(
            primary: spotify,
            browser: suno,
            fallback: spotify,
            selection: .browser
        )

        #expect(selected.title == "Generated Song")
        #expect(selected.source == "Suno · Safari")
    }

    @Test func playingSpotifyFallbackReplacesStalePlayingBrowserMetadata() {
        let primary = MediaSnapshot(
            title: "Old YouTube Video",
            source: "YouTube · Safari",
            isPlaying: true,
            capabilities: [.playPause, .previous, .next, .seek]
        )
        let browser = MediaSnapshot(
            title: "Old YouTube Video",
            source: "YouTube · Safari",
            isPlaying: true,
            volume: 0.5,
            capabilities: [.playPause, .previous, .next, .seek, .volume]
        )
        let spotify = MediaSnapshot(
            title: "Current Spotify Track",
            artist: "Artist",
            source: "Spotify",
            isPlaying: true,
            capabilities: [.playPause, .previous, .next, .seek]
        )
        let selected = MediaProviderHub.preferredSnapshot(
            primary: primary,
            browser: browser,
            fallback: spotify
        )
        #expect(selected.title == "Current Spotify Track")
    }

    @Test func spotifyNotificationMillisecondsAreNormalized() throws {
        let snapshot = try #require(AppleScriptMediaProvider.makeSnapshot(
            from: [
                "Name": "Track",
                "Artist": "Artist",
                "Total Time": NSNumber(value: 245_000),
                "Position": NSNumber(value: 42),
                "Player State": "Playing"
            ],
            source: "Spotify"
        ))
        #expect(snapshot.duration == 245)
        #expect(snapshot.elapsed == 42)
        #expect(snapshot.isPlaying)
    }

    @Test func spotifyAppleScriptDurationIsNormalizedToMinutesAndSeconds() {
        #expect(AppleScriptMediaProvider.normalizedDuration(245_000, source: "Spotify") == 245)
        #expect(MediaTimeFormatter.string(245) == "4:05")
        #expect(MediaTimeFormatter.string(3_723) == "1:02:03")
    }

    @Test func playingYouTubeReplacesPausedSpotifyMetadata() {
        let staleSpotify = MediaSnapshot(
            title: "Paused Spotify Track",
            artist: "Artist",
            source: "Spotify",
            isPlaying: false,
            capabilities: [.playPause, .previous, .next, .seek]
        )
        let youtube = MediaSnapshot(
            title: "Current YouTube Video",
            artist: "Channel",
            source: "YouTube · Safari",
            duration: 600,
            isPlaying: true,
            volume: 0.5,
            capabilities: [.playPause, .previous, .next, .seek, .volume]
        )
        let selected = MediaProviderHub.preferredSnapshot(
            primary: staleSpotify,
            browser: youtube,
            fallback: staleSpotify,
            frontmostBundleIdentifier: "com.apple.Safari"
        )
        #expect(selected.title == "Current YouTube Video")
        #expect(selected.source == "YouTube · Safari")
    }

    @Test func spotifyPlayerStaysSelectedWhileSpotifyIsPlayingAndReceivesCover() {
        let cover = Data([0x01, 0x02, 0x03])
        let remote = MediaSnapshot(
            title: "Current Spotify Track",
            artist: "Artist",
            source: "Spotify",
            isPlaying: true,
            artworkData: cover,
            artworkIdentifier: "remote-cover",
            capabilities: [.playPause, .previous, .next, .seek]
        )
        let spotify = MediaSnapshot(
            title: "Current Spotify Track",
            artist: "Artist",
            source: "Spotify",
            duration: 245,
            elapsed: 42,
            isPlaying: true,
            volume: 0.5,
            artworkIdentifier: "https://i.scdn.co/image/example",
            capabilities: [.playPause, .previous, .next, .seek, .volume]
        )
        let selected = MediaProviderHub.preferredSnapshot(
            primary: remote,
            browser: .empty,
            fallback: spotify
        )
        #expect(selected.source == "Spotify")
        #expect(selected.duration == 245)
        #expect(selected.capabilities.contains(.volume))
        #expect(selected.artworkData == cover)
    }

    @Test func pausedYouTubeSnapshotRemainsSelectable() {
        let youtube = MediaSnapshot(
            title: "Paused YouTube Video",
            artist: "Channel",
            source: "YouTube · Safari",
            duration: 600,
            elapsed: 120,
            isPlaying: false,
            volume: 0.5,
            capabilities: [.playPause, .previous, .next, .seek, .volume]
        )
        let staleSpotify = MediaSnapshot(
            title: "Spotify",
            source: "Spotify",
            isPlaying: false,
            capabilities: [.playPause, .previous, .next, .seek]
        )
        let selected = MediaProviderHub.preferredSnapshot(
            primary: staleSpotify,
            browser: youtube,
            fallback: staleSpotify,
            frontmostBundleIdentifier: "com.apple.Safari",
            current: youtube
        )
        #expect(selected.title == "Paused YouTube Video")
        #expect(!selected.isPlaying)
        #expect(selected.capabilities.contains(.playPause))
    }

    @Test func stoppedSpotifyCanRepresentAnIdlePlayer() throws {
        let snapshot = try #require(AppleScriptMediaProvider.makeSnapshot(
            from: [
                "Name": "Spotify",
                "Artist": "",
                "Duration": NSNumber(value: 0),
                "Position": NSNumber(value: 0),
                "Player State": "Stopped"
            ],
            source: "Spotify"
        ))
        #expect(snapshot.source == "Spotify")
        #expect(!snapshot.isPlaying)
        #expect(snapshot.capabilities.contains(.playPause))

        let youtube = MediaSnapshot(
            title: "YouTube Video",
            source: "YouTube · Safari",
            isPlaying: true,
            capabilities: [.playPause, .seek, .volume]
        )
        let selected = MediaProviderHub.preferredSnapshot(
            primary: youtube,
            browser: youtube,
            fallback: snapshot,
            selection: .spotify
        )
        #expect(selected.source == "Spotify")
        #expect(!selected.isPlaying)
    }

    @Test func youtubeThumbnailTracksCurrentVideoIdentity() {
        let first = BrowserMediaProvider.resolvedThumbnailURL(
            pageURL: "https://www.youtube.com/watch?v=first_123-AB",
            metadataURL: "https://stale.example/initial.jpg"
        )
        let second = BrowserMediaProvider.resolvedThumbnailURL(
            pageURL: "https://music.youtube.com/watch?v=second_456-CD&list=RDAMVM",
            metadataURL: "https://stale.example/initial.jpg"
        )
        let shortLink = BrowserMediaProvider.resolvedThumbnailURL(
            pageURL: "https://youtu.be/third_789-EF?t=4",
            metadataURL: ""
        )
        let playerAheadOfPage = BrowserMediaProvider.resolvedThumbnailURL(
            pageURL: "https://www.youtube.com/watch?v=old_video",
            metadataURL: "https://i.ytimg.com/vi/old_video/hqdefault.jpg",
            videoID: "new_video"
        )

        #expect(first == "https://i.ytimg.com/vi/first_123-AB/hqdefault.jpg")
        #expect(second == "https://i.ytimg.com/vi/second_456-CD/hqdefault.jpg")
        #expect(shortLink == "https://i.ytimg.com/vi/third_789-EF/hqdefault.jpg")
        #expect(playerAheadOfPage == "https://i.ytimg.com/vi/new_video/hqdefault.jpg")
        #expect(first != second)
    }

    @Test func thumbnailResolverKeepsNonYouTubeFallback() {
        #expect(BrowserMediaProvider.resolvedThumbnailURL(
            pageURL: "https://example.com/watch?id=123",
            metadataURL: "https://example.com/cover.jpg"
        ) == "https://example.com/cover.jpg")
    }

    @Test func mediaRemainsReachableAfterOpeningShelf() {
        var reducer = NotchStateReducer()
        #expect(reducer.reduce(.selectModule(.shelf)) == .expanded(.shelf))
        #expect(reducer.reduce(.selectModule(.media)) == .expanded(.media))
    }

    @Test func hoverUsesMediaContextInsteadOfLastSelectedTab() {
        var reducer = NotchStateReducer(useCompactOnHover: true)
        #expect(reducer.reduce(.selectModule(.shelf)) == .expanded(.shelf))
        _ = reducer.reduce(.dismiss)
        _ = reducer.reduce(.mediaAvailabilityChanged(true))
        _ = reducer.reduce(.hoverChanged(true))
        #expect(reducer.reduce(.hoverDelayElapsed) == .compact(.media))
    }

    @Test func manualOpeningStillUsesLastSelectedTab() {
        var reducer = NotchStateReducer()
        _ = reducer.reduce(.selectModule(.shelf))
        _ = reducer.reduce(.dismiss)
        _ = reducer.reduce(.mediaAvailabilityChanged(true))
        #expect(reducer.reduce(.clicked) == .expanded(.shelf))
    }

    @Test func compactMediaCanOpenShelfWithoutExpanding() {
        var reducer = NotchStateReducer(useCompactOnHover: true)
        _ = reducer.reduce(.mediaAvailabilityChanged(true))
        _ = reducer.reduce(.hoverChanged(true))
        #expect(reducer.reduce(.hoverDelayElapsed) == .compact(.media))
        #expect(reducer.reduce(.openCompact(.shelf)) == .compact(.shelf))
        #expect(reducer.reduce(.mediaAvailabilityChanged(true)) == .compact(.shelf))
        #expect(reducer.reduce(.activity(.media(title: "Track", subtitle: "", isPlaying: true, progress: nil))) == .compact(.shelf))
        #expect(reducer.selectedModule == .media)
    }

    @Test func cancelledDragRestoresCompactMedia() {
        var reducer = NotchStateReducer(useCompactOnHover: true)
        _ = reducer.reduce(.mediaAvailabilityChanged(true))
        _ = reducer.reduce(.hoverChanged(true))
        _ = reducer.reduce(.hoverDelayElapsed)
        #expect(reducer.reduce(.dragChanged(true)) == .compact(.shelf))
        #expect(reducer.reduce(.dragChanged(false)) == .compact(.media))
    }

    @Test func completedDropReturnsToMediaAfterConfirmation() {
        var reducer = NotchStateReducer()
        _ = reducer.reduce(.mediaAvailabilityChanged(true))
        _ = reducer.reduce(.clicked)
        _ = reducer.reduce(.pinToggled)
        _ = reducer.reduce(.dragChanged(true))
        guard case .glance = reducer.reduce(.filesDropped(1)) else {
            Issue.record("Expected drop confirmation glance")
            return
        }
        #expect(!reducer.isPinned)
        #expect(reducer.reduce(.dropConfirmationElapsed) == .compact(.media))
    }

    @Test func pinAndInteractionPreventAutomaticClosing() {
        var reducer = NotchStateReducer()
        _ = reducer.reduce(.clicked)
        _ = reducer.reduce(.pinToggled)
        #expect(reducer.reduce(.autoClose) == .expanded(.media))
        #expect(reducer.reduce(.outsideClicked) == .expanded(.media))
        _ = reducer.reduce(.pinToggled)
        _ = reducer.reduce(.interactionChanged(true))
        #expect(reducer.reduce(.autoClose) == .expanded(.media))
        _ = reducer.reduce(.interactionChanged(false))
        #expect(reducer.reduce(.autoClose) == .idle)
    }

    @Test func dragCannotBeDismissed() {
        var reducer = NotchStateReducer()
        _ = reducer.reduce(.dragChanged(true))
        #expect(reducer.reduce(.dismiss) == .compact(.shelf))
        #expect(reducer.reduce(.outsideClicked) == .compact(.shelf))
        #expect(reducer.reduce(.autoClose) == .compact(.shelf))
    }
}
