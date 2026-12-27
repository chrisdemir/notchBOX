import Combine
import Foundation

enum ActivityKind: String, Codable, CaseIterable, Sendable {
    case calendar
    case media
    case timer
    case screenshot
    case shelf
    case battery
    case audioDevice
    case system
    case error
}

enum ActivityPriority: Int, Codable, Comparable, Sendable {
    case background = 100
    case media = 200
    case system = 300
    case userAction = 400
    case critical = 500

    static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
}

enum ActivityStatus: String, Codable, Sendable {
    case active
    case paused
    case completed
    case failed
}

enum ActivityAction: String, Codable, CaseIterable, Sendable {
    case joinMeeting
    case openCalendar
    case pauseResumeTimer
    case restartTimer
    case cancelTimer
    case openScreenshot
    case openShelf
    case dismiss
}

struct TimerActivityState: Codable, Equatable, Sendable {
    var originalDuration: TimeInterval
    var remainingDuration: TimeInterval
    var deadline: Date?

    func remaining(at date: Date) -> TimeInterval {
        guard let deadline else { return max(0, remainingDuration) }
        return max(0, deadline.timeIntervalSince(date))
    }

    func progress(at date: Date) -> Double {
        guard originalDuration > 0 else { return 1 }
        return min(max(1 - remaining(at: date) / originalDuration, 0), 1)
    }
}

struct ActivityDescriptor: Identifiable, Codable, Equatable, Sendable {
    var id: String
    var kind: ActivityKind
    var priority: ActivityPriority
    var status: ActivityStatus
    var title: String
    var subtitle: String
    var symbol: String
    var value: Double?
    var progress: Double?
    var actions: [ActivityAction]
    var createdAt: Date
    var updatedAt: Date
    var expiresAt: Date?
    var timer: TimerActivityState?

    init(
        id: String,
        kind: ActivityKind,
        priority: ActivityPriority,
        status: ActivityStatus = .active,
        title: String,
        subtitle: String = "",
        symbol: String,
        value: Double? = nil,
        progress: Double? = nil,
        actions: [ActivityAction] = [],
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        expiresAt: Date? = nil,
        timer: TimerActivityState? = nil
    ) {
        self.id = id
        self.kind = kind
        self.priority = priority
        self.status = status
        self.title = title
        self.subtitle = subtitle
        self.symbol = symbol
        self.value = value
        self.progress = progress
        self.actions = actions
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.expiresAt = expiresAt
        self.timer = timer
    }

    var isTimerRunning: Bool { kind == .timer && status == .active && timer?.deadline != nil }
    var isHistoryEligible: Bool {
        switch kind {
        case .timer, .screenshot, .shelf, .battery, .audioDevice, .error: true
        case .media, .system, .calendar: false
        }
    }

    func displayedProgress(at date: Date) -> Double? {
        timer?.progress(at: date) ?? progress ?? value
    }

    static func media(title: String, subtitle: String, isPlaying: Bool, progress: Double?) -> Self {
        .init(
            id: "media.current",
            kind: .media,
            priority: .media,
            status: isPlaying ? .active : .paused,
            title: title,
            subtitle: subtitle,
            symbol: isPlaying ? "waveform" : "pause.fill",
            progress: progress
        )
    }

    static func shelf(count: Int, now: Date = Date()) -> Self {
        .init(
            id: "shelf.\(UUID().uuidString)",
            kind: .shelf,
            priority: .userAction,
            title: count == 1
                ? String(localized: "Datei abgelegt")
                : String(format: String(localized: "%lld Dateien abgelegt"), count),
            subtitle: String(localized: "Sicher in deiner Ablage"),
            symbol: "tray.and.arrow.down.fill",
            actions: [.openShelf, .dismiss],
            createdAt: now,
            updatedAt: now,
            expiresAt: now.addingTimeInterval(2.6)
        )
    }

    static func clipboard(_ entry: ClipboardEntry, now: Date = Date()) -> Self {
        let presentation: (String, String, String)
        switch entry.kind {
        case .text:
            let value = entry.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if let url = URL(string: value),
               ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
               let host = url.host {
                presentation = (String(localized: "Link kopiert"), host, "link")
            } else {
                presentation = (
                    String(localized: "Text kopiert"),
                    String(format: String(localized: "%lld Zeichen"), value.count),
                    "text.alignleft"
                )
            }
        case .image:
            presentation = (String(localized: "Bild kopiert"), String(localized: "In der Zwischenablage"), "photo")
        case .files:
            let title = entry.fileURLs.count == 1
                ? String(localized: "Datei kopiert")
                : String(format: String(localized: "%lld Dateien kopiert"), entry.fileURLs.count)
            presentation = (title, entry.title, "doc.on.doc")
        }
        return .init(
            id: "clipboard.\(UUID().uuidString)",
            kind: .system,
            priority: .userAction,
            title: presentation.0,
            subtitle: presentation.1,
            symbol: presentation.2,
            actions: [.dismiss],
            createdAt: now,
            updatedAt: now,
            expiresAt: now.addingTimeInterval(2.4)
        )
    }

    static func update(version: String, now: Date = Date()) -> Self {
        .init(
            id: "update.\(version)",
            kind: .system,
            priority: .system,
            title: String(format: String(localized: "nooksi %@ ist da"), version),
            subtitle: String(localized: "Installieren über das Menüleisten-Symbol"),
            symbol: "arrow.down.circle.fill",
            actions: [.dismiss],
            createdAt: now,
            updatedAt: now,
            expiresAt: now.addingTimeInterval(8)
        )
    }

    static func screenshot(title: String = String(localized: "Screenshot aufgenommen"), now: Date = Date()) -> Self {
        .init(
            id: "screenshot.\(UUID().uuidString)",
            kind: .screenshot,
            priority: .userAction,
            title: title,
            subtitle: String(localized: "Bereit zum Öffnen oder Teilen"),
            symbol: "camera.viewfinder",
            actions: [.openScreenshot, .dismiss],
            createdAt: now,
            updatedAt: now,
            expiresAt: now.addingTimeInterval(5)
        )
    }

    static func system(kind: SystemActivityKind, value: Double, subtitle: String = "", now: Date = Date()) -> Self {
        let presentation: (ActivityKind, ActivityPriority, String, String, TimeInterval)
        switch kind {
        case .battery: presentation = (.battery, .system, String(format: String(localized: "Akku %lld %%"), Int(value * 100)), value < 0.2 ? "battery.25" : "battery.75", 4)
        case .charging: presentation = (.battery, .system, value > 0 ? String(localized: "Laden begonnen") : String(localized: "Laden beendet"), "battery.100percent.bolt", 4)
        case .audioDevice: presentation = (.audioDevice, .system, String(localized: "Audioausgabe geändert"), "airplayaudio", 4)
        }
        return .init(
            id: "system.\(kind.rawValue)",
            kind: presentation.0,
            priority: presentation.1,
            title: presentation.2,
            subtitle: subtitle,
            symbol: presentation.3,
            value: value,
            actions: [.dismiss],
            createdAt: now,
            updatedAt: now,
            expiresAt: now.addingTimeInterval(presentation.4)
        )
    }

    static func error(title: String, subtitle: String, now: Date = Date()) -> Self {
        .init(
            id: "error.\(UUID().uuidString)",
            kind: .error,
            priority: .critical,
            status: .failed,
            title: title,
            subtitle: subtitle,
            symbol: "exclamationmark.triangle.fill",
            actions: [.dismiss],
            createdAt: now,
            updatedAt: now
        )
    }
}

@MainActor
protocol ActivitySource: AnyObject {
    var onActivity: ((ActivityDescriptor) -> Void)? { get set }
    func start()
    func stop()
}

@MainActor
final class ActivityCenter: ObservableObject {
    @Published private(set) var active: [ActivityDescriptor] = []
    @Published private(set) var history: [ActivityDescriptor] = []
    @Published private(set) var selectedID: String?
    @Published private(set) var isManualSelection = false

    var onPresentationRequested: ((ActivityDescriptor) -> Void)?
    var onTimerFinished: ((ActivityDescriptor) -> Void)?

    private let defaults: UserDefaults
    private let historyKey: String
    private let timersKey: String
    private let historyLimit: Int

    init(defaults: UserDefaults = .standard, deviceID: String = DeviceIdentity.current, historyLimit: Int = 10) {
        self.defaults = defaults
        self.historyKey = "activityHistory.\(deviceID)"
        self.timersKey = "activityTimers.\(deviceID)"
        self.historyLimit = historyLimit
        history = defaults.data(forKey: historyKey)
            .flatMap { try? JSONDecoder().decode([ActivityDescriptor].self, from: $0) } ?? []
        active = defaults.data(forKey: timersKey)
            .flatMap { try? JSONDecoder().decode([ActivityDescriptor].self, from: $0) } ?? []
        active = active.filter { $0.kind == .timer && ($0.status == .active || $0.status == .paused) }
        sortActive()
        selectedID = active.first?.id
        tick()
    }

    var selectedActivity: ActivityDescriptor? {
        guard let selectedID else { return active.first }
        return active.first(where: { $0.id == selectedID }) ?? active.first
    }

    /// The running timer that ends first, otherwise a paused one.
    static func currentTimer(in activities: [ActivityDescriptor]) -> ActivityDescriptor? {
        let timers = activities.filter { $0.kind == .timer && $0.timer != nil }
        return timers.filter(\.isTimerRunning).min { $0.timer!.deadline! < $1.timer!.deadline! }
            ?? timers.first { $0.status == .paused }
    }

    var hasRunningTimers: Bool { active.contains { $0.kind == .timer && ($0.status == .active || $0.status == .paused) } }

    func upsert(_ descriptor: ActivityDescriptor, requestPresentation: Bool = false) {
        let oldSelected = selectedActivity
        if let index = active.firstIndex(where: { $0.id == descriptor.id }) {
            var copy = descriptor
            copy.createdAt = active[index].createdAt
            active[index] = copy
        } else {
            active.append(descriptor)
        }
        sortActive()

        if selectedID == nil || selectedActivity == nil {
            selectedID = active.first?.id
            isManualSelection = false
        } else if descriptor.priority == .critical,
                  oldSelected?.priority != .critical {
            selectedID = descriptor.id
            isManualSelection = false
        } else if !isManualSelection,
                  let oldSelected,
                  descriptor.priority > oldSelected.priority {
            selectedID = descriptor.id
        }
        persistTimers()
        if requestPresentation { onPresentationRequested?(descriptor) }
    }

    func remove(id: String, addToHistory: Bool = false) {
        guard let descriptor = active.first(where: { $0.id == id }) else { return }
        active.removeAll { $0.id == id }
        if addToHistory && descriptor.isHistoryEligible { record(descriptor) }
        repairSelection(afterRemoving: id)
        persistTimers()
    }

    func dismissSelected() {
        guard let selectedActivity else { return }
        remove(id: selectedActivity.id, addToHistory: selectedActivity.isHistoryEligible)
    }

    func select(id: String) {
        guard active.contains(where: { $0.id == id }) else { return }
        selectedID = id
        isManualSelection = true
    }

    func selectNext() { moveSelection(by: 1) }
    func selectPrevious() { moveSelection(by: -1) }

    @discardableResult
    func startTimer(duration: TimeInterval, now: Date = Date()) -> String? {
        guard duration.isFinite, duration >= 1 else { return nil }
        let id = "timer.\(UUID().uuidString)"
        let descriptor = ActivityDescriptor(
            id: id,
            kind: .timer,
            priority: .userAction,
            title: String(localized: "Timer"),
            subtitle: String(format: String(localized: "Läuft bis %@"), now.addingTimeInterval(duration).formatted(date: .omitted, time: .shortened)),
            symbol: "timer",
            progress: 0,
            actions: [.pauseResumeTimer, .restartTimer, .cancelTimer],
            createdAt: now,
            updatedAt: now,
            timer: .init(originalDuration: duration, remainingDuration: duration, deadline: now.addingTimeInterval(duration))
        )
        upsert(descriptor, requestPresentation: true)
        select(id: id)
        return id
    }

    func toggleTimer(id: String, now: Date = Date()) {
        guard let index = active.firstIndex(where: { $0.id == id }), var timer = active[index].timer else { return }
        if active[index].status == .active {
            timer.remainingDuration = timer.remaining(at: now)
            timer.deadline = nil
            active[index].status = .paused
            active[index].subtitle = String(localized: "Pausiert")
        } else if active[index].status == .paused {
            timer.deadline = now.addingTimeInterval(timer.remainingDuration)
            active[index].status = .active
            active[index].subtitle = String(format: String(localized: "Läuft bis %@"), timer.deadline!.formatted(date: .omitted, time: .shortened))
        }
        active[index].timer = timer
        active[index].updatedAt = now
        active[index].progress = timer.progress(at: now)
        persistTimers()
    }

    func restartTimer(id: String, now: Date = Date()) {
        guard let index = active.firstIndex(where: { $0.id == id }), var timer = active[index].timer else { return }
        timer.remainingDuration = timer.originalDuration
        timer.deadline = now.addingTimeInterval(timer.originalDuration)
        active[index].timer = timer
        active[index].status = .active
        active[index].priority = .userAction
        active[index].title = String(localized: "Timer")
        active[index].subtitle = String(format: String(localized: "Läuft bis %@"), timer.deadline!.formatted(date: .omitted, time: .shortened))
        active[index].progress = 0
        active[index].expiresAt = nil
        active[index].updatedAt = now
        persistTimers()
    }

    func cancelTimer(id: String) { remove(id: id) }

    func tick(now: Date = Date()) {
        var timersChanged = false
        let timerIDs = active.filter { $0.kind == .timer && $0.status == .active }.map(\.id)
        for id in timerIDs {
            guard let index = active.firstIndex(where: { $0.id == id }), var timer = active[index].timer else { continue }
            let remaining = timer.remaining(at: now)
            if remaining <= 0 {
                timer.remainingDuration = 0
                timer.deadline = nil
                active[index].timer = timer
                active[index].status = .completed
                active[index].priority = .critical
                active[index].title = String(localized: "Timer beendet")
                active[index].subtitle = "\(MediaTimeFormatter.string(timer.originalDuration))"
                active[index].symbol = "timer.circle.fill"
                active[index].progress = 1
                active[index].expiresAt = now.addingTimeInterval(5)
                let completed = active[index]
                record(completed)
                selectedID = id
                isManualSelection = false
                onPresentationRequested?(completed)
                onTimerFinished?(completed)
                timersChanged = true
            }
        }

        let expired = active.filter { descriptor in
            descriptor.expiresAt.map { now >= $0 } ?? false
        }
        for descriptor in expired {
            active.removeAll { $0.id == descriptor.id }
            if descriptor.kind != .timer && descriptor.isHistoryEligible { record(descriptor) }
            repairSelection(afterRemoving: descriptor.id)
        }
        sortActive()
        if timersChanged { persistTimers() }
    }

    func clearHistory() {
        history.removeAll()
        persistHistory()
    }

    func removeHistory(id: String) {
        history.removeAll { $0.id == id }
        persistHistory()
    }

    private func moveSelection(by delta: Int) {
        guard !active.isEmpty else { return }
        let currentIndex = active.firstIndex(where: { $0.id == selectedID }) ?? 0
        let next = (currentIndex + delta + active.count) % active.count
        selectedID = active[next].id
        isManualSelection = true
    }

    private func repairSelection(afterRemoving removedID: String) {
        guard selectedID == removedID || !active.contains(where: { $0.id == selectedID }) else { return }
        selectedID = active.first?.id
        isManualSelection = false
    }

    private func sortActive() {
        active.sort {
            if $0.priority != $1.priority { return $0.priority > $1.priority }
            return $0.updatedAt > $1.updatedAt
        }
    }

    private func record(_ descriptor: ActivityDescriptor) {
        var completed = descriptor
        completed.expiresAt = nil
        history.removeAll { $0.id == completed.id }
        history.insert(completed, at: 0)
        if history.count > historyLimit { history.removeLast(history.count - historyLimit) }
        persistHistory()
    }

    private func persistHistory() {
        defaults.set(try? JSONEncoder().encode(history), forKey: historyKey)
    }

    private func persistTimers() {
        let timers = active.filter { $0.kind == .timer && ($0.status == .active || $0.status == .paused) }
        defaults.set(try? JSONEncoder().encode(timers), forKey: timersKey)
    }
}
