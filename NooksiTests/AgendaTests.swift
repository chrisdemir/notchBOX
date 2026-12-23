import AppKit
import Foundation
import SwiftUI
import Testing
@testable import Nooksi

struct AgendaTests {
    @MainActor private final class PermissionState { var value = CalendarAccess.available }
    private struct FixtureReader: CalendarReading {
        var events: [CalendarEventSnapshot]
        var fails = false
        func read(from start: Date, to end: Date, selected: [String]?) async throws -> ([AgendaCalendar], [CalendarEventSnapshot]) {
            if fails { throw CocoaError(.fileReadUnknown) }
            let calendars = [AgendaCalendar(id: "calendar", title: "Studio", color: [1,0.23,0.19])]
            return (calendars, events.filter { $0.start < end && $0.end > start && (selected == nil || selected!.contains($0.calendarID)) })
        }
    }
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        calendar.firstWeekday = 2
        return calendar
    }
    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }
    private func event(start: Date, end: Date, allDay: Bool = false, id: String = "private-id") -> CalendarEventSnapshot {
        .init(id: id, calendarID: "calendar", calendarName: "Privat", color: [1,0,0], title: "Vertraulicher Termin", start: start, end: end, isAllDay: allDay, meetingURL: URL(string: "https://meet.google.com/secret"))
    }

    @Test func dateRangesRespectLeapYearsWeekStartAndDST() {
        #expect(AgendaLogic.days(containing: date(2024,2,10), range: .month, calendar: calendar).count == 29)
        let week = AgendaLogic.days(containing: date(2026,3,29), range: .week, calendar: calendar)
        #expect(week.count == 7)
        #expect(calendar.component(.weekday, from: week[0]) == 2)
        let days = AgendaLogic.days(containing: date(2026,3,29), range: .today, calendar: calendar)
        #expect(days.count == 1)
        let duration = calendar.dateInterval(of: .day, for: days[0])!.duration
        #expect(abs(duration - 82_800.0) < 0.001)
    }

    @Test func overlapAllDayAndMidnightBoundaries() {
        let day = date(2026,9,12,0)
        let midnight = date(2026,9,13,0)
        let spanning = event(start: date(2026,9,11,23), end: date(2026,9,12,2), id: "spanning")
        let allDay = event(start: day, end: midnight, allDay: true, id: "all")
        let following = event(start: midnight, end: midnight.addingTimeInterval(3600), id: "next")
        let events = AgendaLogic.events([following, spanning, allDay], on: day, calendar: calendar)
        #expect(events.map(\.id) == ["all", "spanning"])
        #expect(AgendaLogic.next([allDay, spanning, following], now: date(2026,9,12,1))?.id == "spanning")
    }

    @Test func meetingLinksRequireKnownHTTPSHosts() {
        #expect(AgendaLogic.meetingURL(url: URL(string: "https://zoom.us.evil.example/j/123"), location: nil, notes: nil) == nil)
        #expect(AgendaLogic.meetingURL(url: URL(string: "javascript:alert(1)"), location: nil, notes: nil) == nil)
        #expect(AgendaLogic.meetingURL(url: nil, location: "https://meet.google.com/abc-defg-hij", notes: nil)?.host == "meet.google.com")
        #expect(AgendaLogic.meetingURL(url: nil, location: nil, notes: "Join https://tenant.zoom.us/j/123")?.host == "tenant.zoom.us")
        #expect(AgendaLogic.meetingURL(url: URL(string: "https://user@zoom.us/j/123"), location: nil, notes: nil) == nil)
    }

    @Test func remindersRespectLeadAndExcludePastAndAllDay() {
        let now = date(2026,9,12)
        let event = event(start: now.addingTimeInterval(600), end: now.addingTimeInterval(3600))
        #expect(!AgendaLogic.due(event, now: now, leadMinutes: 5))
        #expect(AgendaLogic.due(event, now: now, leadMinutes: 10))
        #expect(!AgendaLogic.due(event, now: event.start, leadMinutes: 30))
        var allDay = event; allDay.isAllDay = true
        #expect(!AgendaLogic.due(allDay, now: now, leadMinutes: 30))
        #expect(event.announcementKey.count == 64)
        #expect(!event.announcementKey.contains("private"))
        var rescheduled = event; rescheduled.start = event.start.addingTimeInterval(60)
        #expect(event.announcementKey != rescheduled.announcementKey)
    }

    @Test @MainActor func legacyMigrationPreservesOrderDisabledClockAndHUD() throws {
        let suite = "AgendaMigration.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let key = "settings.\(DeviceIdentity.current)"
        let original = AppSettingsStore(defaults: defaults)
        original.hoverDelay = 0.77
        let originalData = try #require(defaults.data(forKey: key))
        var json = try #require(JSONSerialization.jsonObject(with: originalData) as? [String: Any])
        json["schemaVersion"] = 6
        json["preferredModule"] = "clock"
        json["appearancePreset"] = "ambient"
        json["clock"] = ["showSeconds": true]
        json["modules"] = [["id":"clock", "isEnabled":false], ["id":"screenshots", "isEnabled":true], ["id":"systemHUD", "isEnabled":false], ["id":"files", "isEnabled":true], ["id":"media", "isEnabled":true]]
        defaults.set(try JSONSerialization.data(withJSONObject: json), forKey: key)
        let migrated = AppSettingsStore(defaults: defaults)
        #expect(migrated.preferredModule == .agenda)
        #expect(migrated.modules.map(\.id) == [.agenda, .screenshots, .files, .media])
        #expect(!migrated.module(.agenda).isEnabled)
        #expect(!migrated.audio.showHUD)
        #expect(migrated.hoverDelay == 0.77)
        #expect(migrated.displaySettings.materialStrength == 0.04)
        #expect(migrated.displaySettings.gradientStrength == 0.035)
        #expect(migrated.displaySettings.coverGlow == 0.14)
        let savedData = try #require(defaults.data(forKey: key))
        let saved = try #require(JSONSerialization.jsonObject(with: savedData) as? [String: Any])
        #expect(saved["clock"] == nil)
        #expect(saved["appearancePreset"] == nil)
        #expect(saved["schemaVersion"] as? Int == 11)
        #expect(migrated.globalShortcut == .controlOptionN)
        migrated.agenda.selectedCalendarIDs = []
        #expect(AppSettingsStore(defaults: defaults).agenda.selectedCalendarIDs == [])
    }

    @Test @MainActor func calendarNeverPersistsInHistoryOrTimerStorage() throws {
        let suite = "AgendaPrivacy.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let center = ActivityCenter(defaults: defaults, deviceID: "test")
        let item = ActivityDescriptor(id: "calendar.hash", kind: .calendar, priority: .system, title: "PRIVATE TITLE", symbol: "calendar")
        center.upsert(item)
        center.remove(id: item.id, addToHistory: true)
        #expect(center.history.isEmpty)
        let saved = try #require(defaults.data(forKey: "activityTimers.test"))
        #expect(String(decoding: saved, as: UTF8.self) == "[]")
    }

    @Test func reminderCannotInterruptInteractionsAndRestoresCompact() {
        let item = ActivityDescriptor(id: "calendar.hash", kind: .calendar, priority: .system, title: "Meeting", symbol: "calendar")
        for event in [NotchEvent.hoverChanged(true), .dragChanged(true), .interactionChanged(true), .auxiliarySurfaceChanged(true)] {
            var reducer = NotchStateReducer()
            reducer.reduce(event)
            let before = reducer.state
            reducer.reduce(.activity(item))
            #expect(reducer.state == before)
        }
        var reducer = NotchStateReducer()
        reducer.reduce(.openExpanded(.agenda)); reducer.reduce(.pinToggled)
        reducer.reduce(.activity(item))
        #expect(reducer.state == .expanded(.agenda))
        var compact = NotchStateReducer()
        compact.reduce(.mediaAvailabilityChanged(true))
        compact.reduce(.filesDropped(1)); compact.reduce(.dropConfirmationElapsed)
        compact.reduce(.activity(item))
        #expect(compact.state == .glance(item))
        compact.reduce(.autoClose)
        #expect(compact.state == .compact(.media))
    }

    @Test @MainActor func systemTypographyAndSymbolsRenderUnicode() throws {
        let renderer = ImageRenderer(content: VStack(alignment: .leading, spacing: 16) {
            Text("nooksi / AGENDA").font(NooksiTypography.font(size: 28, weight: .bold))
            Text("Heute · Woche · Monat").font(NooksiTypography.font(size: 16))
            Text("09:41   ÄÖÜ äöü ß   サンダーボルト").font(NooksiTypography.font(size: 14))
            HStack(spacing: 24) { ForEach(NotchModule.allCases, id: \.rawValue) { ModuleGlyph(module: $0) } }
            NooksiProgress(value: 0.6)
        }.foregroundStyle(PremiumDesignTokens.text).padding(24).frame(width: 600).background(PremiumDesignTokens.midnightTop))
        renderer.scale = 2
        let cg = try #require(renderer.cgImage)
        #expect(cg.width == 1200)
        if let path = ProcessInfo.processInfo.environment["NOOKSI_DESIGN_SNAPSHOT"] {
            let data = try #require(NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]))
            try data.write(to: URL(fileURLWithPath: path))
        }
    }

    @Test @MainActor func serviceFiltersAndDeduplicatesAcrossRestarts() async throws {
        let suite = "AgendaService.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let now = Date()
        let upcoming = event(start: now.addingTimeInterval(180), end: now.addingTimeInterval(1800))
        let reader = FixtureReader(events: [upcoming])
        let service = CalendarService(defaults: defaults, reader: reader, accessProvider: { .available })
        var delivered = 0
        service.onReminder = { _ in delivered += 1; return true }
        await service.refresh()?.value
        await service.refresh()?.value
        #expect(delivered == 1)
        let restarted = CalendarService(defaults: defaults, reader: reader, accessProvider: { .available })
        restarted.onReminder = { _ in delivered += 1; return true }
        await restarted.refresh()?.value
        #expect(delivered == 1)
        let ledger = try #require(defaults.dictionary(forKey: "agenda.announcements"))
        #expect(ledger.count == 1)
        #expect(ledger[upcoming.announcementKey] != nil)
        #expect(!String(describing: ledger).contains(upcoming.title))
        var settings = AgendaSettings(); settings.selectedCalendarIDs = []
        service.configure(settings, enabled: true)
        await service.refresh()?.value
        #expect(service.events.isEmpty)
        #expect(service.calendars.count == 1)
    }

    @Test @MainActor func permissionRevocationAndFailuresClearEvents() async throws {
        let suite = "AgendaAccess.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let permission = PermissionState()
        let service = CalendarService(defaults: defaults, reader: FixtureReader(events: [event(start: Date(), end: Date().addingTimeInterval(3600))]), accessProvider: { permission.value })
        await service.refresh()?.value
        #expect(service.events.count == 1)
        permission.value = .denied
        await service.refresh()?.value
        #expect(service.events.isEmpty)
        #expect(service.access == .denied)
        let failing = CalendarService(defaults: defaults, reader: FixtureReader(events: [], fails: true), accessProvider: { .available })
        await failing.refresh()?.value
        #expect(failing.loadFailed)
        #expect(!failing.isLoading)
    }

    @Test @MainActor func agendaRendersThreeRangesAndEmptyPermissionStates() async throws {
        let suite = "AgendaRender.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AppSettingsStore(defaults: defaults)
        let now = Date()
        var meeting = event(start: now.addingTimeInterval(600), end: now.addingTimeInterval(4200)); meeting.title = "Design review"
        let service = CalendarService(defaults: defaults, reader: FixtureReader(events: [meeting]), accessProvider: { .available })
        await service.refresh()?.value
        for range in AgendaRange.allCases {
            settings.agenda.range = range
            for width: CGFloat in [420, 680] {
                let host = NSHostingView(rootView: AgendaView(service: service, settings: settings, expanded: true)
                    .padding(24).frame(width: width, height: 500).background(PremiumDesignTokens.midnightTop).environment(\.colorScheme, .dark))
                host.frame = NSRect(x: 0, y: 0, width: width, height: 500)
                host.layoutSubtreeIfNeeded()
                let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
                host.cacheDisplay(in: host.bounds, to: bitmap)
                if let path = ProcessInfo.processInfo.environment["NOOKSI_DESIGN_SNAPSHOT"] {
                    let url = URL(fileURLWithPath: path).deletingLastPathComponent().appendingPathComponent("nooksi-agenda-\(range.rawValue)-\(Int(width)).png")
                    try #require(bitmap.representation(using: .png, properties: [:])).write(to: url)
                }
            }
        }
        for access in [CalendarAccess.notDetermined, .denied, .restricted, .failed, .available] {
            let empty = CalendarService(defaults: defaults, reader: FixtureReader(events: []), accessProvider: { access })
            let renderer = ImageRenderer(content: AgendaView(service: empty, settings: settings, expanded: true).frame(width: 600, height: 500))
            #expect(renderer.cgImage != nil)
        }
    }
}
