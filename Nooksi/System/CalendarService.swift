import AppKit
import Combine
import EventKit

enum CalendarAccess: Equatable { case notDetermined, denied, restricted, available, failed }

protocol CalendarReading: Sendable {
    func read(from start: Date, to end: Date, selected: [String]?) async throws -> ([AgendaCalendar], [CalendarEventSnapshot])
}

actor CalendarReader: CalendarReading {
    private let store = EKEventStore()

    func read(from start: Date, to end: Date, selected: [String]?) -> ([AgendaCalendar], [CalendarEventSnapshot]) {
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else { return ([], []) }
        let calendars = store.calendars(for: .event)
        let choices = calendars.map { AgendaCalendar(id: $0.calendarIdentifier, title: $0.title, color: Self.color($0.cgColor)) }
        let enabled = calendars.filter { selected == nil || selected!.contains($0.calendarIdentifier) }
        guard !enabled.isEmpty else { return (choices, []) }
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: enabled)
        let events = store.events(matching: predicate).filter { $0.status != .canceled }.map { event in
            CalendarEventSnapshot(id: event.calendarItemIdentifier + "|\(event.startDate.timeIntervalSinceReferenceDate)", calendarID: event.calendar.calendarIdentifier,
                calendarName: event.calendar.title, color: Self.color(event.calendar.cgColor), title: event.title ?? String(localized: "Ohne Titel"),
                start: event.startDate, end: event.endDate, isAllDay: event.isAllDay,
                meetingURL: AgendaLogic.meetingURL(url: event.url, location: event.location, notes: event.notes))
        }
        return (choices.sorted { $0.id < $1.id }, events.sorted { $0.start == $1.start ? $0.id < $1.id : $0.start < $1.start })
    }

    private static func color(_ color: CGColor?) -> [Double] {
        guard let color, let converted = color.converted(to: CGColorSpace(name: CGColorSpace.sRGB)!, intent: .defaultIntent, options: nil), let c = converted.components, c.count >= 3 else { return [1, 0.23, 0.19] }
        return c.prefix(3).map(Double.init)
    }
}

@MainActor
final class CalendarService: ObservableObject {
    @Published private(set) var access: CalendarAccess = .notDetermined
    @Published private(set) var calendars: [AgendaCalendar] = []
    @Published private(set) var events: [CalendarEventSnapshot] = []
    @Published private(set) var isLoading = false
    @Published private(set) var loadFailed = false
    var onReminder: ((CalendarEventSnapshot) -> Bool)?
    private let reader: any CalendarReading
    private let accessProvider: @MainActor () -> CalendarAccess
    private let permissionStore = EKEventStore()
    private let defaults: UserDefaults
    private var announced: [String: Double]
    private var settings = AgendaSettings()
    private var enabled = true
    private var anchor = Date()
    private var task: Task<Void, Never>?
    private var refreshTask: Task<Void, Never>?
    private var subscriptions = Set<AnyCancellable>()
    private var generation = 0
    private let ledgerKey = "agenda.announcements"

    init(defaults: UserDefaults = .standard, reader: any CalendarReading = CalendarReader(), accessProvider: @escaping @MainActor () -> CalendarAccess = CalendarService.systemAccess) {
        self.defaults = defaults
        self.reader = reader
        self.accessProvider = accessProvider
        announced = defaults.dictionary(forKey: "agenda.announcements") as? [String: Double] ?? [:]
        updateAccess()
    }

    func start() {
        guard task == nil else { return }
        for name in [Notification.Name.EKEventStoreChanged, .NSCalendarDayChanged, .NSSystemTimeZoneDidChange] {
            NotificationCenter.default.publisher(for: name).sink { [weak self] _ in
                Task { @MainActor in self?.refresh() }
            }.store(in: &subscriptions)
        }
        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification).sink { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }.store(in: &subscriptions)
        task = Task { [weak self] in
            while !Task.isCancelled {
                self?.refresh()
                try? await Task.sleep(for: .seconds(30))
            }
        }
    }

    func stop() { task?.cancel(); task = nil; refreshTask?.cancel(); subscriptions.removeAll() }

    func configure(_ settings: AgendaSettings, enabled: Bool) {
        self.settings = settings; self.enabled = enabled
        refresh()
    }

    func show(_ date: Date) { anchor = date; refresh() }

    func requestAccess() async {
        updateAccess()
        guard access == .notDetermined else { return }
        do { _ = try await permissionStore.requestFullAccessToEvents(); refresh() }
        catch { access = .failed }
    }

    func updateAccess() {
        let status = accessProvider()
        if status != access { access = status }
    }

    static func systemAccess() -> CalendarAccess {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: .available
        case .notDetermined: .notDetermined
        case .restricted: .restricted
        default: .denied
        }
    }

    @discardableResult func refresh() -> Task<Void, Never>? {
        updateAccess(); generation += 1
        refreshTask?.cancel()
        guard enabled, access == .available else { events = []; calendars = []; isLoading = false; loadFailed = false; return nil }
        let revision = generation
        let cal = Calendar.current, now = Date()
        let first = cal.dateInterval(of: .month, for: anchor)!.start
        let last = cal.date(byAdding: .month, value: 1, to: first)!
        let start = cal.date(byAdding: .day, value: -7, to: first)!
        let end = cal.date(byAdding: .day, value: 7, to: last)!
        let selected = settings.selectedCalendarIDs
        isLoading = events.isEmpty
        refreshTask = Task { [weak self, reader] in
          do {
            var result = try await reader.read(from: start, to: end, selected: selected)
            if now < start || now.addingTimeInterval(86400 * 7) > end {
                let upcoming = try await reader.read(from: now, to: now.addingTimeInterval(86400 * 7), selected: selected)
                let seen = Set(result.1.map(\.id))
                result.1 += upcoming.1.filter { !seen.contains($0.id) }
            }
            guard let self, !Task.isCancelled, revision == self.generation else { return }
            if self.calendars != result.0 { self.calendars = result.0 }
            if self.events != result.1 { self.events = result.1 }
            self.isLoading = false
            self.loadFailed = false
            self.deliverReminders(now: Date())
          } catch {
            guard let self, !Task.isCancelled, revision == self.generation else { return }
            self.isLoading = false; self.loadFailed = true; self.events = []
          }
        }
        return refreshTask
    }

    private func deliverReminders(now: Date) {
        let retained = announced.filter { $0.value > now.addingTimeInterval(-86400).timeIntervalSinceReferenceDate }
        if retained != announced {
            announced = retained
            defaults.set(announced, forKey: ledgerKey)
        }
        guard settings.automaticHints else { return }
        for event in events.sorted(by: { $0.start < $1.start }) where AgendaLogic.due(event, now: now, leadMinutes: settings.leadMinutes) && announced[event.announcementKey] == nil {
            guard onReminder?(event) == true else { continue }
            announced[event.announcementKey] = event.start.timeIntervalSinceReferenceDate
            defaults.set(announced, forKey: ledgerKey)
            break
        }
    }

    func openCalendar() {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.iCal") { NSWorkspace.shared.open(url) }
    }
    func openPrivacy() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") { NSWorkspace.shared.open(url) }
    }
}
