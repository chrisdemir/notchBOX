import CoreGraphics
import Foundation
import Testing
@testable import Nooksi

struct NotchGeometryTests {
    @Test @MainActor func legacyGlobalSettingsAreMigratedWithoutReset() throws {
        let suite = "NooksiTests.settings.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let legacy = #"{"hoverEnabled":false,"hoverDelay":0.44,"autoCloseDelay":6,"displayTarget":"main","shortcutKeyCode":45,"shelfRetention":"manual","autoCollectScreenshots":true,"preferredModule":"shelf","displaySettingsByID":{}}"#
        defaults.set(Data(legacy.utf8), forKey: "settings.\(DeviceIdentity.current)")
        let settings = AppSettingsStore(defaults: defaults)
        #expect(!settings.hoverEnabled)
        #expect(!settings.useCompactOnHover)
        #expect(settings.hoverDelay == 0.44)
        #expect(settings.preferredModule == .shelf)
        #expect(settings.modules.count == FeatureModuleID.allCases.count)
        #expect(settings.module(.agenda).isEnabled)
    }

    @Test @MainActor func compactHoverPreferencePersists() throws {
        let suite = "NooksiTests.compact-hover.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let settings = AppSettingsStore(defaults: defaults)
        #expect(!settings.useCompactOnHover)
        settings.useCompactOnHover = true

        let reloaded = AppSettingsStore(defaults: defaults)
        #expect(reloaded.useCompactOnHover)
    }

    @Test @MainActor func selectingDisplayDoesNotReenterSettingsSetter() throws {
        let suite = "NooksiTests.display-selection.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AppSettingsStore(defaults: defaults)
        settings.selectDisplay(id: "external-display")
        var invalid = settings.displaySettings
        invalid.idleHeight = -100
        invalid.expandedWidth = 5_000
        settings.displaySettings = invalid
        #expect(settings.displaySettings.idleHeight == 0)
        #expect(settings.displaySettings.expandedWidth == 1_000)
        settings.selectDisplay(id: "internal-display")
        var expected = DisplaySettings()
        expected.apply(.signature)
        #expect(settings.displaySettings == expected)
    }

    @Test @MainActor func previousCompactLayoutGetsSpaceForPersistentNavigation() throws {
        let suite = "NooksiTests.navigation-migration.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let stored = #"{"schemaVersion":3,"displaySettingsByID":{"default":{"compactHeight":108}}}"#
        defaults.set(Data(stored.utf8), forKey: "settings.\(DeviceIdentity.current)")
        let settings = AppSettingsStore(defaults: defaults)
        #expect(settings.displaySettings.compactHeight == 132)
    }

    @Test @MainActor func customNotchShapePersistsAcrossSaveAndReload() throws {
        let suite = "NooksiTests.custom-notch-shape.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AppSettingsStore(defaults: defaults)
        var custom = settings.displaySettings
        custom.cornerRadius = 34
        custom.shoulderWidth = 12
        custom.shoulderDepth = 24
        custom.artificialShape = .pill
        custom.artificialNotchVisible = false
        custom.artificialNotchWidth = 240
        custom.ambientNotchMode = .shortcuts
        settings.displaySettings = custom

        let reloaded = AppSettingsStore(defaults: defaults)
        #expect(reloaded.displaySettings.cornerRadius == 34)
        #expect(reloaded.displaySettings.shoulderWidth == 12)
        #expect(reloaded.displaySettings.shoulderDepth == 24)
        #expect(reloaded.displaySettings.artificialShape == .pill)
        #expect(!reloaded.displaySettings.artificialNotchVisible)
        #expect(reloaded.displaySettings.artificialNotchWidth == 240)
        #expect(reloaded.displaySettings.ambientNotchMode == .shortcuts)
    }

    @Test func artificialNotchUsesDedicatedDefaultSizeOnDisplaysWithoutPhysicalNotch() {
        let settings = DisplaySettings()
        let geometry = NotchGeometry.resolve(state: .idle, hasPhysicalNotch: false, notchWidth: 180, physicalNotchHeight: 0, settings: settings)
        #expect(geometry.size.width == 320)
        #expect(geometry.size.height == 30)
        #expect(geometry.hitHeight == 40)
    }

    @Test func legacyDisplaySettingsMigrateWithSafeAppearanceDefaults() throws {
        let data = Data(#"{"idleHeight":9,"activationHeight":12,"compactScale":1,"expandedScale":1,"artificialShape":"notch"}"#.utf8)
        let settings = try JSONDecoder().decode(DisplaySettings.self, from: data)
        #expect(settings.shoulderWidth == 30)
        #expect(settings.shoulderDepth == 16)
        #expect(settings.cornerRadius == 26)
        #expect(settings.artificialNotchWidth == 320)
        #expect(settings.artificialNotchVisible)
        #expect(settings.ambientNotchMode == .smart)
    }

    @Test func ambientSmartPrioritizesMediaAgendaThenShortcuts() {
        let now = Date(timeIntervalSinceReferenceDate: 10_000)
        var media = MediaSnapshot()
        media.title = "Song"
        media.artist = "Artist"
        media.isPlaying = true
        media.capabilities = [.playPause, .next]
        let event = CalendarEventSnapshot(
            id: "event",
            calendarID: "work",
            calendarName: "Work",
            color: [1, 0, 0],
            title: "Standup",
            start: now.addingTimeInterval(600),
            end: now.addingTimeInterval(1_200),
            isAllDay: false,
            meetingURL: nil
        )

        #expect(AmbientNotchResolver.resolve(mode: .smart, hasPhysicalNotch: false, media: media, events: [event], enabledModules: [.media, .agenda], now: now) == .media(media))
        media.isPlaying = false
        #expect(AmbientNotchResolver.resolve(mode: .smart, hasPhysicalNotch: false, media: media, events: [event], enabledModules: [.media, .agenda], now: now) == .media(media))
        media = .empty
        #expect(AmbientNotchResolver.resolve(mode: .smart, hasPhysicalNotch: false, media: media, events: [event], enabledModules: [.media, .agenda], now: now) == .agenda(event))
        #expect(AmbientNotchResolver.resolve(mode: .smart, hasPhysicalNotch: false, media: media, events: [], enabledModules: [.media, .shelf], now: now) == .shortcuts([.media, .shelf]))
    }

    @Test func ambientResolverHonorsModesAndPhysicalNotch() {
        let now = Date(timeIntervalSinceReferenceDate: 20_000)
        var media = MediaSnapshot()
        media.title = "Song"
        media.isPlaying = true
        let event = CalendarEventSnapshot(
            id: "event",
            calendarID: "work",
            calendarName: "Work",
            color: [0, 0.4, 1],
            title: "Review",
            start: now.addingTimeInterval(600),
            end: now.addingTimeInterval(1_200),
            isAllDay: false,
            meetingURL: nil
        )

        #expect(AmbientNotchResolver.resolve(mode: .off, hasPhysicalNotch: false, media: media, events: [event], enabledModules: [.media], now: now) == nil)
        #expect(AmbientNotchResolver.resolve(mode: .smart, hasPhysicalNotch: true, media: media, events: [event], enabledModules: [.media], now: now) == nil)
        #expect(AmbientNotchResolver.resolve(mode: .media, hasPhysicalNotch: false, media: media, events: [event], enabledModules: [.agenda], now: now) == .media(media))
        media.isPlaying = false
        #expect(AmbientNotchResolver.resolve(mode: .media, hasPhysicalNotch: false, media: media, events: [event], enabledModules: [.agenda], now: now) == .media(media))
        media = .empty
        #expect(AmbientNotchResolver.resolve(mode: .media, hasPhysicalNotch: false, media: media, events: [event], enabledModules: [.agenda], now: now) == nil)
        #expect(AmbientNotchResolver.resolve(mode: .agenda, hasPhysicalNotch: false, media: media, events: [event], enabledModules: [.media], now: now) == .agenda(event))
        #expect(AmbientNotchResolver.resolve(mode: .shortcuts, hasPhysicalNotch: false, media: media, events: [event], enabledModules: [.screenshots, .agenda], now: now) == .shortcuts([.screenshots, .agenda]))
    }

    @Test func decodedAppearanceValuesAreClamped() throws {
        let data = Data(#"{"idleHeight":-50,"activationHeight":400,"compactScale":9,"expandedScale":0.1,"artificialShape":"notch","shoulderWidth":200,"shoulderDepth":-1,"cornerRadius":100,"opacity":0,"shadowStrength":9,"animationSpeed":0,"springIntensity":2}"#.utf8)
        let settings = try JSONDecoder().decode(DisplaySettings.self, from: data)
        #expect(settings.idleHeight == 0)
        #expect(settings.activationHeight == 40)
        #expect(settings.compactScale == 1.35)
        #expect(settings.opacity == 0.72)
        #expect(settings.springIntensity == 0.22)
    }

    @Test func zeroPixelModeKeepsHitArea() {
        var settings = DisplaySettings()
        settings.idleHeight = 0; settings.activationHeight = 12
        let geometry = NotchGeometry.resolve(state: .idle, hasPhysicalNotch: false, notchWidth: 180, physicalNotchHeight: 0, settings: settings)
        #expect(geometry.size.height == 0)
        #expect(geometry.hitHeight == 40)
        #expect(geometry.hitWidth == 480)
    }

    @Test func physicalNotchUsesMeasuredHeight() {
        var settings = DisplaySettings(); settings.idleHeight = 0
        let geometry = NotchGeometry.resolve(state: .idle, hasPhysicalNotch: true, notchWidth: 210, physicalNotchHeight: 38, settings: settings)
        #expect(geometry.size == CGSize(width: 210, height: 38))
        #expect(geometry.hitHeight == 56)
        #expect(geometry.hitWidth == 370)
    }

    @Test func expandedScaleIsApplied() {
        var settings = DisplaySettings(); settings.expandedScale = 1.2
        let geometry = NotchGeometry.resolve(state: .expanded(.media), hasPhysicalNotch: false, notchWidth: 180, physicalNotchHeight: 0, settings: settings)
        #expect(geometry.size.width == 816)
        #expect(abs(geometry.size.height - 285.6) < 0.001)
    }

    @Test func smallDisplayClampsCompactPanelAndUsesNarrowLayout() {
        var settings = DisplaySettings()
        settings.compactWidth = 560
        settings.compactHeight = 180
        settings.compactScale = 1.35
        let geometry = NotchGeometry.resolve(
            state: .compact(.media),
            hasPhysicalNotch: false,
            notchWidth: 180,
            physicalNotchHeight: 0,
            settings: settings,
            screenVisibleSize: CGSize(width: 390, height: 240)
        )
        #expect(geometry.size == CGSize(width: 342, height: 216))
        let layout = NotchLayoutMetrics.resolve(containerSize: geometry.size, state: .compact(.media))
        #expect(layout.layoutClass == .narrow)
        #expect(layout.moduleContentSize.height == 168)
    }

    @Test func largePhysicalDisplayPreservesRequestedSizeAndCanBecomeWide() {
        var settings = DisplaySettings()
        settings.expandedWidth = 900
        let geometry = NotchGeometry.resolve(
            state: .expanded(.media),
            hasPhysicalNotch: true,
            notchWidth: 210,
            physicalNotchHeight: 38,
            settings: settings,
            screenVisibleSize: CGSize(width: 1512, height: 940)
        )
        #expect(geometry.size == CGSize(width: 900, height: 238))
        #expect(NotchLayoutMetrics.resolve(containerSize: geometry.size, state: .expanded(.media)).layoutClass == .wide)
    }

    @Test func physicalNotchReservesEnoughWidthForDockOnBothSides() {
        var settings = DisplaySettings()
        settings.compactWidth = 340
        settings.compactScale = 0.75
        let geometry = NotchGeometry.resolve(
            state: .compact(.media),
            hasPhysicalNotch: true,
            notchWidth: 210,
            physicalNotchHeight: 38,
            settings: settings,
            screenVisibleSize: CGSize(width: 1_512, height: 940)
        )
        #expect(geometry.size.width == 490)
    }

    @Test func contentInsetsFollowCurvedNotchShoulders() {
        let layout = NotchLayoutMetrics.resolve(
            containerSize: CGSize(width: 420, height: 196),
            state: .expanded(.media),
            shoulderWidth: 30
        )
        #expect(layout.layoutClass == .narrow)
        #expect(layout.horizontalPadding == 38)
        #expect(layout.contentSize.width == 344)
        #expect(layout.outerPadding == 8)
    }

    @Test func verySmallUserSettingKeepsPrimaryControlsViable() {
        var settings = DisplaySettings()
        settings.compactWidth = 340
        settings.compactHeight = 128
        settings.compactScale = 0.75
        settings.expandedWidth = 520
        settings.expandedHeight = 190
        settings.expandedScale = 0.75
        let compact = NotchGeometry.resolve(state: .compact(.media), hasPhysicalNotch: false, notchWidth: 180, physicalNotchHeight: 0, settings: settings)
        let expanded = NotchGeometry.resolve(state: .expanded(.media), hasPhysicalNotch: false, notchWidth: 180, physicalNotchHeight: 0, settings: settings)
        #expect(compact.size == CGSize(width: 320, height: 104))
        #expect(expanded.size == CGSize(width: 420, height: 196))
    }

    @Test func idleHitAreaAndPanelStayInsideCurrentDisplay() {
        var settings = DisplaySettings()
        settings.idleHeight = 0
        let geometry = NotchGeometry.resolve(
            state: .idle,
            hasPhysicalNotch: false,
            notchWidth: 180,
            physicalNotchHeight: 0,
            settings: settings,
            screenVisibleSize: CGSize(width: 320, height: 200)
        )
        #expect(geometry.size.height == 0)
        #expect(geometry.hitWidth == 272)
        #expect(geometry.hitHeight == 40)
    }

    @Test func changingDisplaysRecomputesLimitsInLogicalPoints() {
        var settings = DisplaySettings()
        settings.expandedWidth = 1_000
        settings.expandedScale = 1.35
        let internalDisplay = NotchGeometry.resolve(state: .expanded(.media), hasPhysicalNotch: true, notchWidth: 210, physicalNotchHeight: 38, settings: settings, screenVisibleSize: CGSize(width: 1_512, height: 940))
        let externalDisplay = NotchGeometry.resolve(state: .expanded(.media), hasPhysicalNotch: false, notchWidth: 180, physicalNotchHeight: 0, settings: settings, screenVisibleSize: CGSize(width: 1_024, height: 720))
        #expect(internalDisplay.size.width == 1_350)
        #expect(externalDisplay.size.width == 976)
        #expect(abs(internalDisplay.size.height - 321.3) < 0.001)
        #expect(abs(externalDisplay.size.height - 321.3) < 0.001)
    }
}
