import Combine
import Foundation
import CryptoKit

enum AgendaRange: String, Codable, CaseIterable, Identifiable, Sendable {
    case today, week, month
    var id: String { rawValue }
    var title: String { switch self { case .today: String(localized: "Heute"); case .week: String(localized: "Woche"); case .month: String(localized: "Monat") } }
}

struct AgendaSettings: Codable, Equatable, Sendable {
    var range: AgendaRange = .today
    var automaticHints = true
    var leadMinutes = 10
    // nil means all calendars, including ones added later; [] means none.
    var selectedCalendarIDs: [String]?
}

struct CalendarEventSnapshot: Identifiable, Equatable, Sendable {
    var id: String
    var calendarID: String
    var calendarName: String
    var color: [Double]
    var title: String
    var start: Date
    var end: Date
    var isAllDay: Bool
    var meetingURL: URL?

    var announcementKey: String {
        SHA256.hash(data: Data("\(id)|\(start.timeIntervalSinceReferenceDate)".utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

struct AgendaCalendar: Identifiable, Equatable, Sendable {
    var id: String
    var title: String
    var color: [Double]
}

/// The day the calendar shows.
@MainActor
final class AgendaDay: ObservableObject {
    @Published var date = Date()
}

enum AgendaLogic {
    static func weeks(ofMonthContaining date: Date, calendar: Calendar = .current) -> Int {
        calendar.range(of: .weekOfMonth, in: .month, for: date)?.count ?? 6
    }

    /// The next events of the coming week, all-day ones excluded.
    static func upcoming(_ events: [CalendarEventSnapshot], now: Date, limit: Int) -> [CalendarEventSnapshot] {
        Array(events.filter { !$0.isAllDay && $0.end > now && $0.start.timeIntervalSince(now) < 7 * 86_400 }
            .sorted { $0.start < $1.start }.prefix(limit))
    }

    static func days(containing date: Date, range: AgendaRange, calendar: Calendar = .current) -> [Date] {
        let unit: Calendar.Component = range == .month ? .month : range == .week ? .weekOfYear : .day
        guard let interval = calendar.dateInterval(of: unit, for: date) else { return [] }
        var result: [Date] = [], day = interval.start
        while day < interval.end {
            result.append(day)
            guard let next = calendar.date(byAdding: .day, value: 1, to: day), next > day else { break }
            day = next
        }
        return result
    }

    static func events(_ events: [CalendarEventSnapshot], on day: Date, calendar: Calendar = .current) -> [CalendarEventSnapshot] {
        guard let interval = calendar.dateInterval(of: .day, for: day) else { return [] }
        return events.filter { $0.start < interval.end && $0.end > interval.start }.sorted {
            if $0.isAllDay != $1.isAllDay { return $0.isAllDay }
            return $0.start == $1.start ? $0.id < $1.id : $0.start < $1.start
        }
    }

    static func next(_ events: [CalendarEventSnapshot], now: Date) -> CalendarEventSnapshot? {
        events.filter { !$0.isAllDay && $0.end > now }.sorted { $0.start < $1.start }.first
    }

    /// "Jetzt", "in 12 Min.", "14:30", "morgen 09:00" or "Fr 09:00".
    static func countdown(to event: CalendarEventSnapshot, now: Date, calendar: Calendar = .current) -> String {
        if event.start <= now { return String(localized: "Jetzt") }
        let minutes = Int(ceil(event.start.timeIntervalSince(now) / 60))
        if minutes < 60 { return String(format: String(localized: "in %lld Min."), minutes) }
        var style = Date.FormatStyle(date: .omitted, time: .shortened)
        style.timeZone = calendar.timeZone
        let time = event.start.formatted(style)
        if calendar.isDate(event.start, inSameDayAs: now) { return time }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(event.start, inSameDayAs: tomorrow) {
            return String(format: String(localized: "morgen %@"), time)
        }
        var weekday = Date.FormatStyle.dateTime.weekday(.abbreviated)
        weekday.timeZone = calendar.timeZone
        return event.start.formatted(weekday) + " " + time
    }

    /// Joining is offered shortly before the start and while a meeting runs.
    static func joinURL(for event: CalendarEventSnapshot, now: Date) -> URL? {
        event.start.timeIntervalSince(now) <= 15 * 60 && event.end > now ? event.meetingURL : nil
    }

    static func due(_ event: CalendarEventSnapshot, now: Date, leadMinutes: Int) -> Bool {
        !event.isAllDay && event.start > now && event.start.timeIntervalSince(now) <= Double(leadMinutes * 60)
    }

    static func meetingURL(url: URL?, location: String?, notes: String?) -> URL? {
        let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
        let text = [location, notes].compactMap { $0 }.joined(separator: "\n")
        let links = detector?.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap(\.url) ?? []
        return ([url].compactMap { $0 } + links).first { link in
            guard link.scheme?.lowercased() == "https", let host = link.host?.lowercased(), link.user == nil else { return false }
            return ["zoom.us", "zoom.com", "meet.google.com", "teams.microsoft.com", "teams.live.com", "webex.com"].contains { host == $0 || host.hasSuffix("." + $0) }
        }
    }
}
