import Combine
import Carbon.HIToolbox
import Foundation

enum GlobalShortcutChoice: String, Codable, CaseIterable, Identifiable, Sendable {
    case controlOptionN
    case controlOptionSpace
    case commandOptionB

    var id: String { rawValue }
    var keyCode: UInt32 {
        switch self {
        case .controlOptionN: UInt32(kVK_ANSI_N)
        case .controlOptionSpace: UInt32(kVK_Space)
        case .commandOptionB: UInt32(kVK_ANSI_B)
        }
    }
    var modifiers: UInt32 {
        switch self {
        case .controlOptionN, .controlOptionSpace: UInt32(controlKey | optionKey)
        case .commandOptionB: UInt32(cmdKey | optionKey)
        }
    }
    var title: String {
        switch self {
        case .controlOptionN: "⌃⌥N"
        case .controlOptionSpace: String(localized: "⌃⌥Leertaste")
        case .commandOptionB: "⌥⌘B"
        }
    }
}

enum FeatureModuleID: String, Codable, CaseIterable, Identifiable, Sendable {
    case media, files, screenshots, agenda
    var id: String { rawValue }
}

struct FeatureModuleConfiguration: Codable, Equatable, Identifiable, Sendable {
    var id: FeatureModuleID
    var isEnabled: Bool

    static let defaults: [Self] = [
        .init(id: .media, isEnabled: true), .init(id: .files, isEnabled: true),
        .init(id: .screenshots, isEnabled: true), .init(id: .agenda, isEnabled: true)
    ]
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
    @Published var globalShortcut: GlobalShortcutChoice { didSet { save() } }
    @Published var shelfRetention: ShelfRetentionPolicy { didSet { save() } }
    @Published var autoCollectScreenshots: Bool { didSet { save() } }
    @Published var clipboardHistoryEnabled: Bool { didSet { save() } }
    @Published var mirrorTimersInMenuBar: Bool { didSet { save() } }
    @Published var hasCompletedOnboarding: Bool { didSet { save() } }
    @Published var preferredModule: NotchModule { didSet { save() } }
    @Published var modules: [FeatureModuleConfiguration] { didSet { save() } }
    @Published var agenda: AgendaSettings { didSet { save() } }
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
        var schemaVersion: Int? = 11
        var hoverEnabled = true
        var useCompactOnHover: Bool?
        var clickEnabled: Bool?
        var pinEnabled: Bool?
        var hoverDelay = 0.12
        var autoCloseDelay = 3.0
        var displayTarget = DisplayTarget.automatic
        var openOnActiveDisplay: Bool?
        var shortcutKeyCode: UInt32?
        var globalShortcut: GlobalShortcutChoice?
        var shelfRetention = ShelfRetentionPolicy.session
        var autoCollectScreenshots: Bool?
        var clipboardHistoryEnabled: Bool?
        var mirrorTimersInMenuBar: Bool?
        var hasCompletedOnboarding: Bool?
        var preferredModule = NotchModule.media
        var modules: [FeatureModuleConfiguration]?
        var agenda: AgendaSettings?
        var screenshots: ScreenshotSettings?
        var audio: AudioSettings?
        var displaySettingsByID: [String: DisplaySettings] = [:]
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let storageKey = "settings.\(DeviceIdentity.current)"
        let storedPayload = defaults.data(forKey: storageKey)
        let payload = storedPayload.flatMap { Self.migrate($0) }.flatMap { try? JSONDecoder().decode(Payload.self, from: $0) } ?? Payload()
        hoverEnabled = payload.hoverEnabled
        useCompactOnHover = payload.useCompactOnHover ?? false
        clickEnabled = payload.clickEnabled ?? true
        pinEnabled = payload.pinEnabled ?? true
        hoverDelay = payload.hoverDelay.settingsClamped(to: 0...1.2)
        autoCloseDelay = payload.autoCloseDelay.settingsClamped(to: 0.8...30)
        displayTarget = payload.displayTarget
        openOnActiveDisplay = payload.openOnActiveDisplay ?? false
        globalShortcut = payload.globalShortcut ?? .controlOptionN
        shelfRetention = payload.shelfRetention
        autoCollectScreenshots = payload.autoCollectScreenshots ?? true
        clipboardHistoryEnabled = payload.clipboardHistoryEnabled ?? false
        mirrorTimersInMenuBar = payload.mirrorTimersInMenuBar ?? false
        hasCompletedOnboarding = payload.hasCompletedOnboarding ?? false
        preferredModule = payload.preferredModule
        modules = Self.normalizedModules(payload.modules ?? FeatureModuleConfiguration.defaults)
        var initialAgenda = payload.agenda ?? AgendaSettings()
        if ![5, 10, 15, 30].contains(initialAgenda.leadMinutes) { initialAgenda.leadMinutes = 10 }
        agenda = initialAgenda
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
        if (payload.schemaVersion ?? 1) < 8 {
            for id in migratedDisplaySettings.keys {
                guard var displaySettings = migratedDisplaySettings[id] else { continue }
                if displaySettings.artificialShape == .notch, displaySettings.idleHeight <= 10 {
                    displaySettings.artificialShape = .pill
                    displaySettings.idleHeight = 16
                }
                migratedDisplaySettings[id] = displaySettings
            }
        }
        if (payload.schemaVersion ?? 1) < 10 {
            for id in migratedDisplaySettings.keys {
                guard var displaySettings = migratedDisplaySettings[id] else { continue }
                if displaySettings.artificialNotchVisible, displaySettings.ambientNotchMode != .off {
                    if displaySettings.idleHeight <= 18 { displaySettings.idleHeight = 30 }
                    if displaySettings.artificialNotchWidth <= 220 { displaySettings.artificialNotchWidth = 320 }
                }
                migratedDisplaySettings[id] = displaySettings
            }
        }
        displaySettingsByID = migratedDisplaySettings
        var initialDisplaySettings = migratedDisplaySettings["default"] ?? DisplaySettings()
        initialDisplaySettings.apply(.signature)
        initialDisplaySettings.clamp()
        storedDisplaySettings = initialDisplaySettings
        isLoading = false
        if storedPayload != nil { save() }
    }

    func selectDisplay(id: String) {
        guard id != activeDisplayID else { return }
        displaySettingsByID[activeDisplayID] = displaySettings
        activeDisplayID = id
        var selected: DisplaySettings
        if let stored = displaySettingsByID[id] {
            selected = stored
        } else {
            selected = DisplaySettings()
            selected.apply(.signature)
        }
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

    func resetAppearance() {
        var reset = DisplaySettings()
        reset.apply(.signature)
        displaySettings = reset
    }
    func resetModules() { modules = FeatureModuleConfiguration.defaults }
    func resetAll() {
        defaults.removeObject(forKey: key)
        hoverEnabled = true; useCompactOnHover = false; clickEnabled = true; pinEnabled = true
        hoverDelay = 0.12; autoCloseDelay = 3; displayTarget = .automatic; openOnActiveDisplay = false
        globalShortcut = .controlOptionN; shelfRetention = .session; autoCollectScreenshots = true; clipboardHistoryEnabled = false
        mirrorTimersInMenuBar = false; hasCompletedOnboarding = false
        preferredModule = .media
        modules = FeatureModuleConfiguration.defaults; agenda = AgendaSettings(); screenshots = ScreenshotSettings(); audio = AudioSettings()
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
            globalShortcut: globalShortcut,
            shelfRetention: shelfRetention,
            autoCollectScreenshots: autoCollectScreenshots,
            clipboardHistoryEnabled: clipboardHistoryEnabled,
            mirrorTimersInMenuBar: mirrorTimersInMenuBar,
            hasCompletedOnboarding: hasCompletedOnboarding,
            preferredModule: preferredModule,
            modules: modules,
            agenda: agenda,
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
        if !result.contains(where: \.isEnabled), let index = result.firstIndex(where: { $0.id == .media }) { result[index].isEnabled = true }
        return result
    }

    private static func migrate(_ data: Data) -> Data? {
        guard var json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        if json["preferredModule"] as? String == "clock" { json["preferredModule"] = "agenda" }
        if let modules = json["modules"] as? [[String: Any]] {
            var audio = json["audio"] as? [String: Any] ?? [:]
            if let hud = modules.first(where: { $0["id"] as? String == "systemHUD" }) {
                audio["showHUD"] = (audio["showHUD"] as? Bool ?? true) && (hud["isEnabled"] as? Bool ?? true)
            }
            if !audio.isEmpty {
                var defaults = (try? JSONSerialization.jsonObject(with: JSONEncoder().encode(AudioSettings()))) as? [String: Any] ?? [:]
                defaults.merge(audio) { _, new in new }; json["audio"] = defaults
            }
            json["modules"] = modules.compactMap { module -> [String: Any]? in
                guard let raw = module["id"] as? String else { return nil }
                let id = raw == "clock" ? "agenda" : raw
                guard FeatureModuleID(rawValue: id) != nil else { return nil }
                return ["id": id, "isEnabled": module["isEnabled"] as? Bool ?? true]
            }
        }
        json.removeValue(forKey: "clock")
        json.removeValue(forKey: "appearancePreset")
        json.removeValue(forKey: "showAdvancedAppearance")
        if json["globalShortcut"] == nil {
            json["globalShortcut"] = GlobalShortcutChoice.controlOptionN.rawValue
        }
        json.removeValue(forKey: "shortcutKeyCode")
        json["schemaVersion"] = 11
        return try? JSONSerialization.data(withJSONObject: json)
    }
}

private extension Comparable {
    func settingsClamped(to range: ClosedRange<Self>) -> Self { min(max(self, range.lowerBound), range.upperBound) }
}
