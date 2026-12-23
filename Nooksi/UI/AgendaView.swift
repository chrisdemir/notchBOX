import AppKit
import SwiftUI

struct AgendaView: View {
    @ObservedObject private var service: CalendarService
    @ObservedObject private var settings: AppSettingsStore
    let expanded: Bool
    @State private var selectedDay = Date()
    @State private var now = Date()
    private let ticker = Timer.publish(every: 30, on: .main, in: .common).autoconnect()

    init(model: AppModel, expanded: Bool) {
        self.init(service: model.calendar, settings: model.settings, expanded: expanded)
    }

    init(service: CalendarService, settings: AppSettingsStore, expanded: Bool) {
        _service = ObservedObject(wrappedValue: service)
        _settings = ObservedObject(wrappedValue: settings)
        self.expanded = expanded
    }

    var body: some View {
        Group {
            if service.access != .available { permissionState }
            else if service.loadFailed {
                VStack(spacing: 12) {
                    Text("Kalender konnte nicht geladen werden.")
                    Button("Erneut versuchen") { service.refresh() }.buttonStyle(PrimaryButtonStyle())
                }
            }
            else if !expanded { compact }
            else { agenda }
        }
        .font(NooksiTypography.content(size: 14))
        .foregroundStyle(PremiumDesignTokens.text)
        .tint(PremiumDesignTokens.interactive)
        .task { service.show(selectedDay); await service.requestAccess() }
        .onReceive(ticker) { date in
            if Calendar.current.isDate(selectedDay, inSameDayAs: now), !Calendar.current.isDate(now, inSameDayAs: date) { selectedDay = date }
            now = date
        }
        .onChange(of: selectedDay) { _, day in service.show(day) }
    }

    private var permissionState: some View {
        VStack(spacing: 12) {
            if expanded {
                ModuleGlyph(module: .agenda).frame(width: 28, height: 28)
                Text("Dein Tag. Im Blick.").font(NooksiTypography.font(size: 22, weight: .bold))
            }
            Text(service.access == .restricted ? "Kalenderzugriff ist eingeschränkt." : "Verbinde deine macOS-Kalender mit nooksi.")
                .multilineTextAlignment(.center)
            Button(service.access == .notDetermined ? "Kalender verbinden" : "Kalenderfreigabe öffnen") {
                if service.access == .notDetermined { Task { await service.requestAccess() } }
                else { service.openPrivacy() }
            }.buttonStyle(PrimaryButtonStyle())
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var compact: some View {
        Group {
            if let event = AgendaLogic.next(service.events, now: now) { eventRow(event) }
            else { Label("Keine anstehenden Termine", systemImage: "calendar.badge.checkmark") }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var agenda: some View {
        VStack(alignment: .leading, spacing: 12) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 16) { rangePicker.frame(width: 260); Spacer(minLength: 0); periodControls }
                VStack(spacing: 8) { rangePicker; HStack { Spacer(); periodControls } }
            }
            HStack {
                Text(selectedDay.formatted(.dateTime.month(.wide).year())).font(NooksiTypography.font(size: 20, weight: .bold))
                Spacer()
                Button { service.openCalendar() } label: {
                    NooksiSymbol(name: "arrow.up.forward.square", role: .tertiary, compact: true)
                }
                .buttonStyle(NooksiGlassIconButtonStyle(role: .tertiary, compact: true))
                .help("Kalender öffnen")
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    if settings.agenda.range != .today { daySelector.padding(.bottom, 8) }
                    Text(selectedDay.formatted(.dateTime.weekday(.wide).day().month()))
                        .font(NooksiTypography.font(size: 12, weight: .semibold))
                        .foregroundStyle(PremiumDesignTokens.secondary)
                    let events = AgendaLogic.events(service.events, on: selectedDay)
                    if service.isLoading { ProgressView("Termine werden geladen …") }
                    else if settings.agenda.selectedCalendarIDs == [] { Text("Alle Kalender ausgeblendet") }
                    else if service.calendars.isEmpty { Text("Keine Kalender verfügbar") }
                    else if events.isEmpty { Text("Raum für deinen Tag.").padding(.vertical, 16) }
                    ForEach(events) { event in
                        if event.id == events.first?.id, event.isAllDay { Text("Ganztägig").foregroundStyle(PremiumDesignTokens.secondary) }
                        if Calendar.current.isDateInToday(selectedDay), event.id == events.first(where: { !$0.isAllDay && $0.end > now })?.id {
                            Label("Jetzt", systemImage: "circle.fill").foregroundStyle(PremiumDesignTokens.interactive)
                        }
                        eventRow(event)
                    }
                }
            }
        }
    }

    private var rangePicker: some View {
        NooksiSegments(values: AgendaRange.allCases, selection: Binding(get: { settings.agenda.range }, set: { settings.agenda.range = $0 }), title: { $0.title })
            .accessibilityLabel("Zeitraum")
    }

    private var periodControls: some View {
        GlassEffectContainer(spacing: NooksiControlTokens.compactControlSpacing) {
            HStack(spacing: NooksiControlTokens.compactControlSpacing) {
                Button { navigate(-1) } label: {
                    NooksiSymbol(name: "chevron.left", role: .tertiary, compact: true)
                }
                .buttonStyle(NooksiGlassIconButtonStyle(role: .tertiary, compact: true))
                .accessibilityLabel("Vorheriger Zeitraum")

                Button("Heute") { selectedDay = now }
                    .buttonStyle(.glass)
                    .controlSize(.small)

                Button { navigate(1) } label: {
                    NooksiSymbol(name: "chevron.right", role: .tertiary, compact: true)
                }
                .buttonStyle(NooksiGlassIconButtonStyle(role: .tertiary, compact: true))
                .accessibilityLabel("Nächster Zeitraum")
            }
        }
        .fixedSize()
    }

    private var daySelector: some View {
        let cal = Calendar.current
        let days = AgendaLogic.days(containing: selectedDay, range: settings.agenda.range)
        let offset = settings.agenda.range == .month ? (cal.component(.weekday, from: days.first ?? selectedDay) - cal.firstWeekday + 7) % 7 : 0
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 4) {
            ForEach(0..<7, id: \.self) { index in
                Text(cal.veryShortStandaloneWeekdaySymbols[(cal.firstWeekday - 1 + index) % 7])
                    .font(NooksiTypography.font(size: 10, weight: .semibold))
                    .foregroundStyle(PremiumDesignTokens.secondary)
            }
            ForEach(0..<offset, id: \.self) { _ in Color.clear.frame(height: 30) }
            ForEach(days, id: \.self) { day in
                Button { selectedDay = day } label: {
                    let selected = cal.isDate(day, inSameDayAs: selectedDay)
                    VStack(spacing: 2) {
                        Text("\(cal.component(.day, from: day))")
                            .font(NooksiTypography.font(size: 12, weight: selected ? .bold : .medium))
                            .foregroundStyle(selected ? PremiumDesignTokens.text : PremiumDesignTokens.secondary)
                        HStack(spacing: 2) {
                            let events = AgendaLogic.events(service.events, on: day)
                            ForEach(Array(events.prefix(3).enumerated()), id: \.offset) { _, event in
                                Circle().fill(color(event.color)).frame(width: 3, height: 3)
                            }
                        }.frame(height: 4)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 32)
                    .background(
                        selected ? PremiumDesignTokens.selectedSurface : PremiumDesignTokens.surface1,
                        in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .stroke(
                                selected
                                    ? PremiumDesignTokens.interactive.opacity(0.38)
                                    : (cal.isDateInToday(day) ? PremiumDesignTokens.text.opacity(0.42) : Color.clear),
                                lineWidth: selected ? 0.8 : 0.6
                            )
                    }
                }.buttonStyle(.plain).accessibilityLabel(day.formatted(date: .complete, time: .omitted))
                    .accessibilityAddTraits(cal.isDate(day, inSameDayAs: selectedDay) ? .isSelected : [])
            }
        }
    }

    private func eventRow(_ event: CalendarEventSnapshot) -> some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 2).fill(color(event.color)).frame(width: 4)
            VStack(alignment: .leading, spacing: 4) {
                Text(event.title).font(NooksiTypography.content(size: 15, weight: .semibold)).lineLimit(2)
                Text(event.isAllDay ? String(localized: "Ganztägig") : event.start.formatted(date: .omitted, time: .shortened) + " – " + event.end.formatted(date: .omitted, time: .shortened))
                    .font(NooksiTypography.content(size: 12))
                    .foregroundStyle(PremiumDesignTokens.secondary)
                if !expanded, event.start > now { Text(String(format: String(localized: "In %lld Minuten"), max(1, Int(ceil(event.start.timeIntervalSince(now) / 60))))) }
                if expanded { Text(event.calendarName).font(NooksiTypography.content(size: 11)).foregroundStyle(PremiumDesignTokens.secondary) }
            }
            Spacer(minLength: 0)
            if let url = event.meetingURL {
                Button("Beitreten") { NSWorkspace.shared.open(url) }.buttonStyle(PrimaryButtonStyle())
            }
        }
        .padding(12)
        .background(PremiumDesignTokens.surface1, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(PremiumDesignTokens.hairline, lineWidth: 0.5)
        }
    }

    private func color(_ rgb: [Double]) -> Color { rgb.count >= 3 ? Color(red: rgb[0], green: rgb[1], blue: rgb[2]) : PremiumDesignTokens.interactive }
    private func navigate(_ direction: Int) {
        let unit: Calendar.Component = settings.agenda.range == .month ? .month : settings.agenda.range == .week ? .weekOfYear : .day
        if let date = Calendar.current.date(byAdding: unit, value: direction, to: selectedDay) { selectedDay = date }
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
