import Combine
import Foundation

enum FeatureModuleID: String, Codable, CaseIterable, Identifiable, Sendable {
    case media, files, screenshots, clock, systemVolume, systemHUD
    var id: String { rawValue }
}

enum ModulePosition: String, Codable, CaseIterable, Identifiable, Sendable {
    case leading, center, trailing
    var id: String { rawValue }
}

enum LiveActivityBehavior: String, Codable, CaseIterable, Identifiable, Sendable {
    case replace, coexist, hide
    var id: String { rawValue }
}

struct FeatureModuleConfiguration: Codable, Equatable, Identifiable, Sendable {
    var id: FeatureModuleID
    var isEnabled: Bool
    var showInCompact: Bool
    var showInExpanded: Bool
    var position: ModulePosition
    var liveActivityBehavior: LiveActivityBehavior

    static let defaults: [Self] = [
        .init(id: .media, isEnabled: true, showInCompact: true, showInExpanded: true, position: .leading, liveActivityBehavior: .replace),
        .init(id: .files, isEnabled: true, showInCompact: true, showInExpanded: true, position: .trailing, liveActivityBehavior: .replace),
        .init(id: .screenshots, isEnabled: true, showInCompact: false, showInExpanded: true, position: .trailing, liveActivityBehavior: .coexist),
        .init(id: .clock, isEnabled: true, showInCompact: true, showInExpanded: true, position: .trailing, liveActivityBehavior: .hide),
        .init(id: .systemVolume, isEnabled: true, showInCompact: false, showInExpanded: true, position: .trailing, liveActivityBehavior: .coexist),
        .init(id: .systemHUD, isEnabled: true, showInCompact: true, showInExpanded: false, position: .center, liveActivityBehavior: .replace)
    ]
}

enum ClockPlacement: String, Codable, CaseIterable, Identifiable, Sendable {
    case idle, compact, expanded, everywhere
    var id: String { rawValue }
}

struct ClockSettings: Codable, Equatable, Sendable {
    var use24HourTime = true
    var showSeconds = false
    var showDate = true
    var detailedDate = false
    var placement = ClockPlacement.compact
}

enum ScreenshotCaptureMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case area, window, display
    var id: String { rawValue }
}

struct ScreenshotSettings: Codable, Equatable, Sendable {
    var defaultMode = ScreenshotCaptureMode.area
    var destinationPath: String?
    var addToShelf = true
    var copyToClipboard = false
    var previewDuration = 5.0
    var cleanupInterval = 300.0
    var areaShortcutKeyCode: UInt32 = 18
    var windowShortcutKeyCode: UInt32 = 19
    var displayShortcutKeyCode: UInt32 = 20
}

struct AudioSettings: Codable, Equatable, Sendable {
    var isEnabled = true
    var showMute = true
    var showOutputPicker = true
    var showHUD = true
    var showConnectedDevices = true
}

@MainActor
final class AppSettingsStore: ObservableObject {
    @Published var hoverEnabled: Bool { didSet { save() } }
    @Published var useCompactOnHover: Bool { didSet { save() } }
    @Published var clickEnabled: Bool { didSet { save() } }
    @Published var pinEnabled: Bool { didSet { save() } }
    @Published var hoverDelay: Double { didSet { save() } }
    @Published var autoCloseDelay: Double { didSet { save() } }
    @Published var displayTarget: DisplayTarget { didSet { save() } }
    @Published var openOnActiveDisplay: Bool { didSet { save() } }
    @Published var shortcutKeyCode: UInt32 { didSet { save() } }
    @Published var shelfRetention: ShelfRetentionPolicy { didSet { save() } }
    @Published var autoCollectScreenshots: Bool { didSet { save() } }
    @Published var preferredModule: NotchModule { didSet { save() } }
    @Published var modules: [FeatureModuleConfiguration] { didSet { save() } }
    @Published var clock: ClockSettings { didSet { save() } }
    @Published var screenshots: ScreenshotSettings { didSet { save() } }
    @Published var audio: AudioSettings { didSet { save() } }
    @Published private var storedDisplaySettings: DisplaySettings
    var displaySettings: DisplaySettings {
        get { storedDisplaySettings }
        set {
            var safeValue = newValue
            safeValue.clamp()
            storedDisplaySettings = safeValue
            displaySettingsByID[activeDisplayID] = safeValue
            save()
        }
    }

    private let defaults: UserDefaults
    private var key: String { "settings.\(DeviceIdentity.current)" }
    private var activeDisplayID = "default"
    private var displaySettingsByID: [String: DisplaySettings]
    private var isLoading = true

    private struct Payload: Codable {
        var schemaVersion: Int? = 5
        var hoverEnabled = true
        var useCompactOnHover: Bool?
        var clickEnabled: Bool?
        var pinEnabled: Bool?
        var hoverDelay = 0.12
        var autoCloseDelay = 3.0
        var displayTarget = DisplayTarget.automatic
        var openOnActiveDisplay: Bool?
        var shortcutKeyCode: UInt32 = 45
        var shelfRetention = ShelfRetentionPolicy.session
        var autoCollectScreenshots: Bool?
        var preferredModule = NotchModule.media
        var modules: [FeatureModuleConfiguration]?
        var clock: ClockSettings?
        var screenshots: ScreenshotSettings?
        var audio: AudioSettings?
        var displaySettingsByID: [String: DisplaySettings] = [:]
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let storageKey = "settings.\(DeviceIdentity.current)"
        let payload = defaults.data(forKey: storageKey).flatMap { try? JSONDecoder().decode(Payload.self, from: $0) } ?? Payload()
        hoverEnabled = payload.hoverEnabled
        useCompactOnHover = payload.useCompactOnHover ?? false
        clickEnabled = payload.clickEnabled ?? true
        pinEnabled = payload.pinEnabled ?? true
        hoverDelay = payload.hoverDelay.settingsClamped(to: 0...1.2)
        autoCloseDelay = payload.autoCloseDelay.settingsClamped(to: 0.8...30)
        displayTarget = payload.displayTarget
        openOnActiveDisplay = payload.openOnActiveDisplay ?? false
        shortcutKeyCode = payload.shortcutKeyCode
        shelfRetention = payload.shelfRetention
        autoCollectScreenshots = payload.autoCollectScreenshots ?? true
        preferredModule = payload.preferredModule
        var initialModules = Self.normalizedModules(payload.modules ?? FeatureModuleConfiguration.defaults)
        // Clock and screenshot settings existed before their expanded modules did.
        // Enable the newly functional clock once when migrating those installations.
        if (payload.schemaVersion ?? 1) < 3,
           let clockIndex = initialModules.firstIndex(where: { $0.id == .clock }) {
            initialModules[clockIndex].isEnabled = true
            initialModules[clockIndex].showInExpanded = true
        }
        modules = initialModules
        clock = payload.clock ?? ClockSettings()
        screenshots = payload.screenshots ?? ScreenshotSettings()
        audio = payload.audio ?? AudioSettings()
        var migratedDisplaySettings = payload.displaySettingsByID
        if (payload.schemaVersion ?? 1) < 4 {
            for id in migratedDisplaySettings.keys {
                guard var displaySettings = migratedDisplaySettings[id] else { continue }
                displaySettings.compactHeight = max(displaySettings.compactHeight, 132)
                migratedDisplaySettings[id] = displaySettings
            }
        }
        displaySettingsByID = migratedDisplaySettings
        var initialDisplaySettings = migratedDisplaySettings["default"] ?? DisplaySettings()
        initialDisplaySettings.clamp()
        storedDisplaySettings = initialDisplaySettings
        isLoading = false
    }

    func selectDisplay(id: String) {
        guard id != activeDisplayID else { return }
        displaySettingsByID[activeDisplayID] = displaySettings
        activeDisplayID = id
        var selected = displaySettingsByID[id] ?? DisplaySettings()
        selected.clamp()
        displaySettings = selected
    }

    func module(_ id: FeatureModuleID) -> FeatureModuleConfiguration {
        modules.first(where: { $0.id == id }) ?? FeatureModuleConfiguration.defaults.first(where: { $0.id == id })!
    }

    func updateModule(_ id: FeatureModuleID, _ update: (inout FeatureModuleConfiguration) -> Void) {
        guard let index = modules.firstIndex(where: { $0.id == id }) else { return }
        var copy = modules[index]
        update(&copy)
        modules[index] = copy
    }

    func moveModules(from offsets: IndexSet, to destination: Int) {
        var result = modules
        let moving = offsets.sorted().map { result[$0] }
        for index in offsets.sorted(by: >) { result.remove(at: index) }
        let removedBeforeDestination = offsets.filter { $0 < destination }.count
        result.insert(contentsOf: moving, at: max(0, min(result.count, destination - removedBeforeDestination)))
        modules = result
    }

    func resetAppearance() { displaySettings = DisplaySettings() }
    func resetModules() { modules = FeatureModuleConfiguration.defaults }
    func resetAll() {
        defaults.removeObject(forKey: key)
        hoverEnabled = true; useCompactOnHover = false; clickEnabled = true; pinEnabled = true
        hoverDelay = 0.12; autoCloseDelay = 3; displayTarget = .automatic; openOnActiveDisplay = false
        shortcutKeyCode = 45; shelfRetention = .session; autoCollectScreenshots = true; preferredModule = .media
        modules = FeatureModuleConfiguration.defaults; clock = ClockSettings(); screenshots = ScreenshotSettings(); audio = AudioSettings()
        displaySettingsByID.removeAll(); displaySettings = DisplaySettings()
        save()
    }

    private func save() {
        guard !isLoading else { return }
        displaySettingsByID[activeDisplayID] = displaySettings
        let payload = Payload(
            hoverEnabled: hoverEnabled,
            useCompactOnHover: useCompactOnHover,
            clickEnabled: clickEnabled,
            pinEnabled: pinEnabled,
            hoverDelay: hoverDelay,
            autoCloseDelay: autoCloseDelay,
            displayTarget: displayTarget,
            openOnActiveDisplay: openOnActiveDisplay,
            shortcutKeyCode: shortcutKeyCode,
            shelfRetention: shelfRetention,
            autoCollectScreenshots: autoCollectScreenshots,
            preferredModule: preferredModule,
            modules: modules,
            clock: clock,
            screenshots: screenshots,
            audio: audio,
            displaySettingsByID: displaySettingsByID
        )
        defaults.set(try? JSONEncoder().encode(payload), forKey: key)
    }

    private static func normalizedModules(_ stored: [FeatureModuleConfiguration]) -> [FeatureModuleConfiguration] {
        var seen = Set<FeatureModuleID>()
        var result = stored.filter { seen.insert($0.id).inserted }
        for item in FeatureModuleConfiguration.defaults where !seen.contains(item.id) { result.append(item) }
        return result
    }
}

private extension Comparable {
    func settingsClamped(to range: ClosedRange<Self>) -> Self { min(max(self, range.lowerBound), range.upperBound) }
}
