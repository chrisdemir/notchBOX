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
        #expect(settings.hoverDelay == 0.44)
        #expect(settings.preferredModule == .shelf)
        #expect(settings.modules.count == FeatureModuleID.allCases.count)
        #expect(settings.module(.agenda).isEnabled)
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

    @Test @MainActor func versionTwelveAdoptsTheNewLookAndKeepsUserChoices() throws {
        let suite = "NooksiTests.v12.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let stored = #"{"schemaVersion":11,"hoverEnabled":true,"hoverDelay":0.12,"autoCloseDelay":3,"displayTarget":"builtIn","shelfRetention":"manual","preferredModule":"agenda","displaySettingsByID":{"default":{"artificialShape":"island","artificialNotchWidth":280,"shoulderWidth":30,"expandedWidth":680}}}"#
        defaults.set(Data(stored.utf8), forKey: "settings.\(DeviceIdentity.current)")
        let settings = AppSettingsStore(defaults: defaults)
        #expect(settings.hoverDelay == 0.4)
        #expect(settings.displayTarget == .builtIn)
        #expect(settings.shelfRetention == .manual)
        #expect(!settings.showsClipboardFeedback)
        #expect(settings.weather.isEnabled)
        #expect(settings.displaySettings.artificialShape == .island)
        #expect(settings.displaySettings.artificialNotchWidth == 280)
        #expect(settings.displaySettings.expandedWidth == 640)
        #expect(settings.displaySettings.matchesMenuBar)

        // The migration runs once; later choices are left alone.
        settings.hoverDelay = 0.1
        settings.displaySettings.shoulderWidth = 30
        let reloaded = AppSettingsStore(defaults: defaults)
        #expect(reloaded.hoverDelay == 0.1)
        #expect(reloaded.displaySettings.shoulderWidth == 30)
    }

    private let notch = CGSize(width: 320, height: 24)

    @Test func idleIslandHasExactlyTheRequestedSizeAndGrowsWhenTouched() {
        let idle = NotchGeometry.resolve(state: .idle, hasPhysicalNotch: false, notchSize: notch, settings: .init())
        #expect(idle.size == notch)
        let touched = NotchGeometry.resolve(state: .idle, isHovering: true, hasPhysicalNotch: false, notchSize: notch, settings: .init())
        #expect(touched.size.width > idle.size.width && touched.size.height > idle.size.height)
        let physical = NotchGeometry.resolve(state: .idle, isHovering: true, hasPhysicalNotch: true, notchSize: notch, settings: .init())
        #expect(physical.size == notch)
    }

    private let housing = CGSize(width: 185, height: 32)

    @Test func closedIslandNeverReachesBelowTheHousing() {
        for leading in NotchAccessory.allCases {
            for trailing in NotchAccessory.allCases {
                for hovering in [false, true] {
                    let sides = NotchAccessories(leading: leading, trailing: trailing)
                    let geometry = NotchGeometry.resolve(state: .idle, isHovering: hovering, hasPhysicalNotch: true, notchSize: housing, settings: .init(), accessories: sides)
                    #expect(geometry.size.height == housing.height)
                    // The gap between both sides lies exactly on the housing.
                    let left = geometry.centerOffset - geometry.size.width / 2
                    let shoulder = sides.isEmpty ? 0 : NotchGeometry.housingShoulder
                    #expect(abs(left + shoulder + leading.width + housing.width / 2) < 0.001, "\(sides)")
                }
            }
        }
        let open = NotchGeometry.resolve(state: .expanded(.media), hasPhysicalNotch: true, notchSize: housing, settings: .init(), accessories: .init(leading: .weather, trailing: .none))
        #expect(open.centerOffset == 0)
    }

    @Test func notchModeOverridesTheDetection() throws {
        #expect(NotchMode.automatic.usesPhysicalLayout(detected: true) && !NotchMode.automatic.usesPhysicalLayout(detected: false))
        #expect(NotchMode.physical.usesPhysicalLayout(detected: false))
        #expect(!NotchMode.artificial.usesPhysicalLayout(detected: true))
        // Settings from before this version keep working, with the defaults.
        let old = try JSONDecoder().decode(DisplaySettings.self, from: Data(#"{"artificialNotchWidth":280}"#.utf8))
        #expect(old.notchMode == .automatic && old.artificialNotchWidth == 280)
        #expect(old.notchAccessories == .init(leading: .waveform, trailing: .playPause))
        var changed = old
        changed.notchMode = .physical; changed.notchAccessories = .init(leading: .agenda, trailing: .none)
        #expect(try JSONDecoder().decode(DisplaySettings.self, from: JSONEncoder().encode(changed)) == changed)
    }

    @Test @MainActor func sidesWithoutContentGiveTheirRoomBack() {
        let model = AppModel(defaults: .temporary())
        model.updateDisplay(hasPhysicalNotch: true, notchSize: housing, screenSize: .init(width: 1_512, height: 982), scale: 2)
        #expect(model.notchAccessories.isEmpty && model.geometry.size == housing)
        let start = Date()
        var song = MediaSnapshot(title: "Titel", artist: "Kanal", source: "Safari", duration: 100, elapsed: 1, isPlaying: true,
                                 artworkData: nil, artworkIdentifier: "x", capabilities: [.playPause, .next])
        model.receiveMediaSnapshot(song, now: start)
        #expect(model.notchAccessories == .init(leading: .waveform, trailing: .playPause))
        #expect(model.idleControlsWidth > 0 && model.idleLeadingControlsWidth == 0)
        song.isPlaying = false
        model.receiveMediaSnapshot(song, now: start)
        model.updateNotchAccessories(now: start.addingTimeInterval(60))
        #expect(!model.notchAccessories.isEmpty)
        model.updateNotchAccessories(now: start.addingTimeInterval(AmbientNotchResolver.pausedMediaLifetime + 1))
        #expect(model.notchAccessories.isEmpty)
        // Without a housing nothing stands beside it.
        model.updateDisplay(hasPhysicalNotch: false, notchSize: notch, screenSize: .init(width: 1_440, height: 900), scale: 2)
        #expect(model.notchAccessories.isEmpty)
    }

    @Test func buttonsOnBothSidesOfTheHousingDoNotOpen() {
        let region = PointerRegion(topCenter: .init(x: 720, y: 900), size: .init(width: 265, height: 32), shoulderWidth: 6, controlsWidth: 40, leadingControlsWidth: 40)
        #expect(region.isOnControls(.init(x: 600, y: 890)) && region.isOnControls(.init(x: 840, y: 890)))
        #expect(!region.isOnControls(.init(x: 720, y: 890)))
    }

    @Test func openIslandFitsSmallDisplaysAndAlwaysFitsThePanel() {
        for screen in [CGSize(width: 390, height: 240), .init(width: 1_440, height: 900)] {
            for scale in [0.75, 1, 1.35] {
                var settings = DisplaySettings(); settings.expandedScale = scale
                let panel = NotchGeometry.panelSize(hasPhysicalNotch: false, notchSize: notch, settings: settings, screenSize: screen)
                for module in NotchModule.allCases {
                    let size = NotchGeometry.resolve(state: .expanded(module), hasPhysicalNotch: false, notchSize: notch, settings: settings, shelfRows: 8, screenSize: screen).size
                    #expect(size.width <= screen.width && size.height <= screen.height)
                    #expect(size.width <= panel.width && size.height <= panel.height)
                }
            }
        }
    }

    @Test func calendarIsAsTallAsItsContent() {
        func height(_ events: Int) -> CGFloat { AgendaLayout.height(isMonth: false, eventCount: events, weeks: 5) }
        #expect((140...190).contains(height(0)))
        #expect(height(1) - height(0) < AgendaLayout.rowHeight)
        #expect(height(3) - height(2) == AgendaLayout.rowHeight + AgendaLayout.rowSpacing)
        #expect(height(50) == AgendaLayout.maximumHeight)
        // The month needs no more room for events; they scroll beside it.
        let month = AgendaLayout.height(isMonth: true, eventCount: 0, weeks: 5)
        #expect(month == AgendaLayout.height(isMonth: true, eventCount: 50, weeks: 5))
        #expect(AgendaLayout.height(isMonth: true, eventCount: 0, weeks: 6) - month == AgendaLayout.monthRowHeight)
        let panel = NotchGeometry.panelSize(hasPhysicalNotch: false, notchSize: notch, settings: .init(), screenSize: .init(width: 1_440, height: 900))
        #expect(panel.height >= AgendaLayout.maximumHeight)
    }

    @Test func physicalNotchLeavesRoomForNavigationOnBothSides() {
        var settings = DisplaySettings(); settings.expandedWidth = 520; settings.expandedScale = 0.75
        let size = NotchGeometry.resolve(state: .expanded(.media), hasPhysicalNotch: true, notchSize: .init(width: 210, height: 38), settings: settings).size
        #expect(size.width >= 490)
    }

    @Test func pointerZoneMatchesTheVisibleShape() {
        let region = PointerRegion(topCenter: .init(x: 720, y: 900), size: notch, shoulderWidth: 12)
        // Top edge, from below and just inside the sides.
        #expect(region.contains(.init(x: 720, y: 900), wasInside: false))
        #expect(region.contains(.init(x: 720, y: 877), wasInside: false))
        #expect(region.contains(.init(x: 570, y: 890), wasInside: false))
        // Directly next to or below it, clicks belong to other apps.
        #expect(!region.contains(.init(x: 720, y: 875), wasInside: false))
        #expect(!region.contains(.init(x: 558, y: 890), wasInside: false))
        #expect(!region.contains(.init(x: 882, y: 890), wasInside: false))
    }

    @Test func pointerZoneToleratesTenPointsWhenLeavingAndReachesOutForDrags() {
        let region = PointerRegion(topCenter: .init(x: 720, y: 900), size: notch, shoulderWidth: 12)
        #expect(region.contains(.init(x: 720, y: 868), wasInside: true))
        #expect(!region.contains(.init(x: 720, y: 864), wasInside: true))
        #expect(region.contains(.init(x: 720, y: 852), wasInside: false, isDragging: true))
        #expect(!region.contains(.init(x: 720, y: 840), wasInside: false, isDragging: true))
    }

    @Test func invisibleIslandKeepsAReachableEdge() {
        let region = PointerRegion(topCenter: .init(x: 720, y: 900), size: .init(width: 320, height: 0), shoulderWidth: 0, minimumHeight: 8)
        #expect(region.contains(.init(x: 720, y: 893), wasInside: false))
        #expect(!region.contains(.init(x: 720, y: 890), wasInside: false))
    }

    @Test func decodedAppearanceValuesAreClamped() throws {
        let data = Data(#"{"idleHeight":-50,"activationHeight":400,"compactScale":9,"expandedScale":0.1,"artificialShape":"notch","shoulderWidth":200,"shoulderDepth":-1,"cornerRadius":100,"opacity":0,"springIntensity":2}"#.utf8)
        let settings = try JSONDecoder().decode(DisplaySettings.self, from: data)
        #expect(settings.idleHeight == 0)
        #expect(settings.activationHeight == 40)
        #expect(settings.expandedScale == 0.75)
        #expect(settings.shoulderWidth == 42)
        #expect(settings.opacity == 0.72)
        #expect(settings.springIntensity == 0.22)
    }

    @Test @MainActor func makingRoomForMenusIsOffUntilChosenAndIsKept() {
        let defaults = UserDefaults.temporary()
        let settings = AppSettingsStore(defaults: defaults)
        #expect(!settings.islandAvoidsMenus)
        settings.islandAvoidsMenus = true
        #expect(AppSettingsStore(defaults: defaults).islandAvoidsMenus)
    }

    @Test func islandMakesRoomForMenus() {
        // Short menus change nothing; Chrome's reach almost to the middle.
        #expect(NotchGeometry.menuInset(menusEnd: 0, notchWidth: 320, screenWidth: 1_440) == 0)
        #expect(NotchGeometry.menuInset(menusEnd: 540, notchWidth: 320, screenWidth: 1_440) == 0)
        let inset = NotchGeometry.menuInset(menusEnd: 690, notchWidth: 320, screenWidth: 1_440)
        #expect(inset == 134)
        for hovering in [false, true] {
            let geometry = NotchGeometry.resolve(
                state: .idle, isHovering: hovering, hasPhysicalNotch: false, notchSize: .init(width: 320, height: 30), settings: .init(), menuInset: inset
            )
            #expect(720 + geometry.centerOffset - geometry.size.width / 2 == 694)
            #expect(720 + geometry.centerOffset + geometry.size.width / 2 == (hovering ? 889 : 880))
        }
        // Even endless menus leave the cover and the bars.
        #expect(320 - NotchGeometry.menuInset(menusEnd: 1_300, notchWidth: 320, screenWidth: 1_440) == NotchGeometry.minimumIdleWidth)
        // Opened, the island is in the middle again.
        let open = NotchGeometry.resolve(
            state: .expanded(.media), hasPhysicalNotch: false, notchSize: .init(width: 320, height: 30), settings: .init(), menuInset: inset
        )
        #expect(open.centerOffset == 0)
    }

    @Test func menusAreMeasuredOnTheirOwnDisplay() {
        let screens = [CGRect(x: 0, y: 0, width: 1_440, height: 900), CGRect(x: 1_440, y: 0, width: 1_920, height: 1_080)]
        #expect(AppMenuObserver.end(of: [.init(x: 600, y: 0, width: 68, height: 30), .init(x: 668, y: 0, width: 22, height: 30)], screens: screens) == 690)
        #expect(AppMenuObserver.end(of: [.init(x: 1_840, y: 0, width: 60, height: 24)], screens: screens) == 460)
        #expect(AppMenuObserver.end(of: [], screens: screens) == nil)
        #expect(AppMenuObserver.end(of: [.zero], screens: screens) == nil)
    }

    @Test @MainActor func aTimerTakesTheRightSideWhileNothingPlays() throws {
        let model = AppModel(defaults: .temporary())
        model.updateDisplay(hasPhysicalNotch: true, notchSize: housing, screenSize: .init(width: 1_512, height: 982), scale: 2)
        let id = try #require(model.startTimer(minutes: 5))
        #expect(model.currentTimer?.id == id)
        #expect(model.notchAccessories == .init(leading: .none, trailing: .timer))
        var song = MediaSnapshot(title: "Titel", artist: "", source: "Safari", duration: 100, elapsed: 1, isPlaying: true,
                                 artworkData: nil, artworkIdentifier: "x", capabilities: [.playPause])
        model.receiveMediaSnapshot(song)
        #expect(model.notchAccessories == .init(leading: .waveform, trailing: .playPause))
        song.isPlaying = false
        model.receiveMediaSnapshot(song)
        #expect(model.notchAccessories == .init(leading: .waveform, trailing: .timer))
        model.cancelTimer(id)
        #expect(model.currentTimer == nil && model.notchAccessories.trailing == .playPause)
    }
}
