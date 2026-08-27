import CoreGraphics
import Foundation
import Testing
@testable import NotchBox

struct NotchGeometryTests {
    @Test @MainActor func legacyGlobalSettingsAreMigratedWithoutReset() throws {
        let suite = "NotchBoxTests.settings.\(UUID().uuidString)"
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
        #expect(settings.module(.clock).isEnabled)
        #expect(settings.module(.clock).showInExpanded)
    }

    @Test @MainActor func compactHoverPreferencePersists() throws {
        let suite = "NotchBoxTests.compact-hover.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let settings = AppSettingsStore(defaults: defaults)
        #expect(!settings.useCompactOnHover)
        settings.useCompactOnHover = true

        let reloaded = AppSettingsStore(defaults: defaults)
        #expect(reloaded.useCompactOnHover)
    }

    @Test @MainActor func selectingDisplayDoesNotReenterSettingsSetter() throws {
        let suite = "NotchBoxTests.display-selection.\(UUID().uuidString)"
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
        #expect(settings.displaySettings == DisplaySettings())
    }

    @Test @MainActor func previousCompactLayoutGetsSpaceForPersistentNavigation() throws {
        let suite = "NotchBoxTests.navigation-migration.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let stored = #"{"schemaVersion":3,"displaySettingsByID":{"default":{"compactHeight":108}}}"#
        defaults.set(Data(stored.utf8), forKey: "settings.\(DeviceIdentity.current)")
        let settings = AppSettingsStore(defaults: defaults)
        #expect(settings.displaySettings.compactHeight == 132)
    }

    @Test func legacyDisplaySettingsMigrateWithSafeAppearanceDefaults() throws {
        let data = Data(#"{"idleHeight":9,"activationHeight":12,"compactScale":1,"expandedScale":1,"artificialShape":"notch"}"#.utf8)
        let settings = try JSONDecoder().decode(DisplaySettings.self, from: data)
        #expect(settings.shoulderWidth == 30)
        #expect(settings.shoulderDepth == 16)
        #expect(settings.cornerRadius == 26)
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
        #expect(geometry.hitWidth == 360)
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
}
