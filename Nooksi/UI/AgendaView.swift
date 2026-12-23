import AppKit
import SwiftUI

/// A week with the events of one day, or the whole month beside them. The
/// island takes its height from `AgendaLayout`.
struct AgendaView: View {
    @ObservedObject private var service: CalendarService
    @ObservedObject private var settings: AppSettingsStore
    @ObservedObject private var day: AgendaDay
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var namespace
    @State private var now = Date()
    private let ticker = Timer.publish(every: 30, on: .main, in: .common).autoconnect()

    init(model: AppModel) {
        self.init(service: model.calendar, settings: model.settings, day: model.agendaDay)
    }

    init(service: CalendarService, settings: AppSettingsStore, day: AgendaDay) {
        _service = ObservedObject(wrappedValue: service)
        _settings = ObservedObject(wrappedValue: settings)
        _day = ObservedObject(wrappedValue: day)
    }

    private var showsMonth: Bool { settings.agenda.range == .month }

    var body: some View {
        Group {
            if service.access != .available { permissionState }
            else if service.loadFailed {
                VStack(spacing: 12) {
                    Text("Kalender konnte nicht geladen werden.")
                    Button("Erneut versuchen") { service.refresh() }.buttonStyle(PrimaryButtonStyle())
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            else { agenda }
        }
        .foregroundStyle(PremiumDesignTokens.text)
        .tint(PremiumDesignTokens.interactive)
        .task { service.show(day.date); await service.requestAccess() }
        .onReceive(ticker) { date in
            if Calendar.current.isDate(day.date, inSameDayAs: now), !Calendar.current.isDate(now, inSameDayAs: date) { day.date = date }
            now = date
        }
        .onChange(of: day.date) { _, date in service.show(date) }
    }

    private var permissionState: some View {
        VStack(spacing: 10) {
            Text(service.access == .restricted ? "Kalenderzugriff ist eingeschränkt." : "Verbinde deine macOS-Kalender mit nooksi.")
                .font(NooksiTypography.content(size: 13))
                .foregroundStyle(PremiumDesignTokens.secondary)
                .multilineTextAlignment(.center)
            Button(service.access == .notDetermined ? "Kalender verbinden" : "Kalenderfreigabe öffnen") {
                if service.access == .notDetermined { Task { await service.requestAccess() } }
                else { service.openPrivacy() }
            }.buttonStyle(PrimaryButtonStyle())
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var agenda: some View {
        VStack(alignment: .leading, spacing: AgendaLayout.spacing) {
            header.frame(height: AgendaLayout.headerHeight)
            if showsMonth {
                HStack(alignment: .top, spacing: IslandLayout.columnSpacing) {
                    month.frame(width: 252)
                    events
                }
            } else {
                week.frame(height: AgendaLayout.weekHeight)
                events
            }
        }
        .animation(reduceMotion ? nil : NooksiMotion.container, value: showsMonth)
    }

    private var header: some View {
        HStack(spacing: 2) {
            Button { settings.agenda.range = showsMonth ? .week : .month } label: {
                HStack(spacing: 5) {
                    Text(day.date.formatted(.dateTime.month(.wide).year()))
                        .font(NooksiTypography.font(size: 16, weight: .semibold))
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(PremiumDesignTokens.secondary)
                        .rotationEffect(.degrees(showsMonth ? 180 : 0))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(PremiumPressButtonStyle())
            .help(showsMonth ? "Woche zeigen" : "Monat zeigen")
            Spacer(minLength: 8)
            if !Calendar.current.isDate(day.date, inSameDayAs: now) {
                Button("Heute") { select(now) }.buttonStyle(NooksiPillButtonStyle()).padding(.trailing, 4)
            }
            iconButton("chevron.left", label: "Vorheriger Zeitraum") { navigate(-1) }
            iconButton("chevron.right", label: "Nächster Zeitraum") { navigate(1) }
            iconButton("arrow.up.forward.app", label: "Kalender öffnen") { service.openCalendar() }
        }
        .padding(.trailing, -6)
    }

    private func iconButton(_ symbol: String, label: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 12, weight: .semibold)).quietSymbol()
        }
        .buttonStyle(NooksiIconButtonStyle(role: .tertiary))
        .help(label)
        .accessibilityLabel(label)
    }

    private var week: some View {
        HStack(spacing: 0) {
            ForEach(AgendaLogic.days(containing: day.date, range: .week), id: \.self) { date in
                Button { select(date) } label: {
                    VStack(spacing: 3) {
                        Text(date.formatted(.dateTime.weekday(.abbreviated)))
                            .font(NooksiTypography.font(size: 11, weight: .medium))
                            .foregroundStyle(PremiumDesignTokens.secondary)
                        dayNumber(date, diameter: 26)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PremiumPressButtonStyle())
                .modifier(DayAccessibility(date: date, isSelected: isSelected(date)))
            }
        }
    }

    private var month: some View {
        let calendar = Calendar.current
        let days = AgendaLogic.days(containing: day.date, range: .month)
        let offset = (calendar.component(.weekday, from: days.first ?? day.date) - calendar.firstWeekday + 7) % 7
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 0) {
            ForEach(0..<7, id: \.self) { index in
                Text(calendar.veryShortStandaloneWeekdaySymbols[(calendar.firstWeekday - 1 + index) % 7])
                    .font(NooksiTypography.font(size: 11, weight: .medium))
                    .foregroundStyle(PremiumDesignTokens.tertiary)
                    .frame(height: 16)
            }
            ForEach(0..<offset, id: \.self) { index in Color.clear.frame(height: AgendaLayout.monthRowHeight).id("empty\(index)") }
            ForEach(days, id: \.self) { date in
                Button { select(date) } label: {
                    dayNumber(date, diameter: 23)
                        .frame(maxWidth: .infinity).frame(height: AgendaLayout.monthRowHeight)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PremiumPressButtonStyle())
                .modifier(DayAccessibility(date: date, isSelected: isSelected(date)))
            }
        }
    }

    /// White disc for the selected day, red number for today, a dot for events.
    private func dayNumber(_ date: Date, diameter: CGFloat) -> some View {
        let isToday = Calendar.current.isDate(date, inSameDayAs: now)
        let marker = AgendaLogic.events(service.events, on: date).first
        return Text(date.formatted(.dateTime.day()))
            .font(NooksiTypography.font(size: 13, weight: isSelected(date) || isToday ? .bold : .medium).monospacedDigit())
            .foregroundStyle(isSelected(date) ? Color.black : (isToday ? Color(red: 1, green: 0.40, blue: 0.36) : PremiumDesignTokens.text))
            .frame(width: diameter, height: diameter)
            .background {
                if isSelected(date) { Circle().fill(.white).matchedGeometryEffect(id: "day", in: namespace) }
            }
            .overlay(alignment: .bottom) {
                if let marker, !isSelected(date) {
                    Circle().fill(Color(rgb: marker.color)).frame(width: 4, height: 4).offset(y: 1)
                }
            }
    }

    @ViewBuilder private var events: some View {
        let items = AgendaLogic.events(service.events, on: day.date)
        if items.isEmpty {
            Text(emptyMessage)
                .font(NooksiTypography.content(size: 13))
                .foregroundStyle(PremiumDesignTokens.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: showsMonth ? .center : .leading)
        } else {
            let current = Calendar.current.isDate(day.date, inSameDayAs: now)
                ? items.first { !$0.isAllDay && $0.end > now }?.id : nil
            ScrollView {
                VStack(spacing: AgendaLayout.rowSpacing) {
                    ForEach(items) { row($0, isCurrent: $0.id == current) }
                }
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    private var emptyMessage: String {
        if service.isLoading { return String(localized: "Termine werden geladen …") }
        if settings.agenda.selectedCalendarIDs == [] { return String(localized: "Alle Kalender ausgeblendet") }
        if service.calendars.isEmpty { return String(localized: "Keine Kalender verfügbar") }
        return String(localized: "Keine Termine an diesem Tag")
    }

    private func row(_ event: CalendarEventSnapshot, isCurrent: Bool) -> some View {
        HStack(spacing: 10) {
            Capsule().fill(Color(rgb: event.color)).frame(width: 3, height: 26)
            VStack(alignment: .leading, spacing: 1) {
                Text(event.title).font(NooksiTypography.font(size: 13, weight: .semibold))
                Text(event.isAllDay ? String(localized: "Ganztägig") : event.start.formatted(date: .omitted, time: .shortened) + " – " + event.end.formatted(date: .omitted, time: .shortened))
                    .font(NooksiTypography.content(size: 11).monospacedDigit())
                    .foregroundStyle(PremiumDesignTokens.secondary)
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            if isCurrent {
                Text(AgendaLogic.countdown(to: event, now: now))
                    .font(NooksiTypography.font(size: 11, weight: .semibold).monospacedDigit())
                    .foregroundStyle(PremiumDesignTokens.secondary)
            }
            if let url = event.meetingURL {
                Button("Beitreten") { NSWorkspace.shared.open(url) }
                    .buttonStyle(NooksiPillButtonStyle(tint: isCurrent ? .white : nil))
            }
        }
        .padding(.horizontal, 10)
        .frame(height: AgendaLayout.rowHeight)
        .background(Color.white.opacity(isCurrent ? 0.13 : 0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .help(event.calendarName)
    }

    private func isSelected(_ date: Date) -> Bool { Calendar.current.isDate(date, inSameDayAs: day.date) }

    private func select(_ date: Date) {
        withAnimation(reduceMotion ? nil : NooksiMotion.container) { day.date = date }
    }

    private func navigate(_ direction: Int) {
        if let date = Calendar.current.date(byAdding: showsMonth ? .month : .weekOfYear, value: direction, to: day.date) { select(date) }
    }

    private struct DayAccessibility: ViewModifier {
        let date: Date
        let isSelected: Bool
        func body(content: Content) -> some View {
            content
                .accessibilityLabel(date.formatted(date: .complete, time: .omitted))
                .accessibilityAddTraits(isSelected ? .isSelected : [])
        }
    }
}

struct AgendaSettingsView: View {
    @ObservedObject private var service: CalendarService
    @ObservedObject private var settings: AppSettingsStore
    init(model: AppModel) { _service = ObservedObject(wrappedValue: model.calendar); _settings = ObservedObject(wrappedValue: model.settings) }
    var body: some View {
        Section("Agenda") {
            Button(service.access == .available ? "Kalender öffnen" : "Kalender verbinden") {
                if service.access == .available { service.openCalendar() }
                else if service.access == .notDetermined { Task { await service.requestAccess() } }
                else { service.openPrivacy() }
            }
            Toggle("Terminhinweise", isOn: Binding(get: { settings.agenda.automaticHints }, set: { settings.agenda.automaticHints = $0 }))
            Picker("Vorlauf", selection: Binding(get: { settings.agenda.leadMinutes }, set: { settings.agenda.leadMinutes = $0 })) {
                ForEach([5, 10, 15, 30], id: \.self) { Text("\($0) min").tag($0) }
            }
            ForEach(service.calendars) { calendar in
                Toggle(calendar.title, isOn: Binding(get: { settings.agenda.selectedCalendarIDs?.contains(calendar.id) ?? true }, set: { enabled in
                    var selected = settings.agenda.selectedCalendarIDs ?? service.calendars.map(\.id)
                    selected.removeAll { $0 == calendar.id }
                    if enabled { selected.append(calendar.id) }
                    settings.agenda.selectedCalendarIDs = selected
                }))
            }
            Button("Alle Kalender verwenden") { settings.agenda.selectedCalendarIDs = nil }
        }
    }
}
