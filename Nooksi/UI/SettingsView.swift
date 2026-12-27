import AppKit
import ServiceManagement
import SwiftUI

enum SettingsSection: String, CaseIterable, Identifiable {
    case general, island, behavior, modules, calendar, clipboard, screenshots, audio, activities, about
    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .general: "Allgemein"
        case .island: "Insel & Notch"
        case .behavior: "Bedienung"
        case .modules: "Seiten"
        case .calendar: "Kalender & Wetter"
        case .clipboard: "Zwischenablage"
        case .screenshots: "Screenshots"
        case .audio: "Ton"
        case .activities: "Aktivitäten"
        case .about: "Über nooksi"
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape.fill"
        case .island: "rectangle.topthird.inset.filled"
        case .behavior: "cursorarrow.motionlines"
        case .modules: "square.grid.2x2.fill"
        case .calendar: "calendar"
        case .clipboard: "doc.on.clipboard.fill"
        case .screenshots: "camera.viewfinder"
        case .audio: "speaker.wave.2.fill"
        case .activities: "timer"
        case .about: "info.circle.fill"
        }
    }

    static let groups: [[Self]] = [[.general, .island, .behavior, .modules], [.calendar, .clipboard, .screenshots, .audio, .activities], [.about]]
}

struct SettingsView: View {
    @ObservedObject private var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Namespace private var namespace
    @State private var selection: SettingsSection
    @State private var artwork = ResolvedArtwork()

    init(model: AppModel, section: SettingsSection = .general) {
        _model = ObservedObject(wrappedValue: model)
        _selection = State(initialValue: section)
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            detail
        }
        .foregroundStyle(PremiumDesignTokens.text)
        .font(NooksiTypography.content(size: 13))
        .tint(PremiumDesignTokens.interactive)
        .preferredColorScheme(.dark)
        .environment(\.colorScheme, .dark)
        .background {
            ZStack {
                Color.black
                // The same colours as in the island, as a still and faint glow.
                if let backdrop = artwork.backdrop, !reduceTransparency, contrast != .increased {
                    LivingCoverBackground(backdrop: backdrop, isMoving: false).opacity(0.34).transition(.opacity)
                }
                SettingsWindowConfigurator().frame(width: 0, height: 0)
            }
            .ignoresSafeArea()
        }
        .frame(minWidth: 780, minHeight: 580)
        .task(id: model.media.artworkRevision) {
            let resolved = ResolvedArtwork.resolve(model.media)
            withAnimation(reduceMotion ? nil : NooksiMotion.crossfade) { artwork = resolved }
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 10) {
                NooksiAppIconView(size: 36)
                Text(verbatim: "nooksi").font(NooksiTypography.font(size: 18, weight: .bold))
            }
            .padding(.leading, 8)
            ForEach(SettingsSection.groups, id: \.self) { group in
                VStack(spacing: 2) { ForEach(group) { row($0) } }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        // Room for the window buttons above.
        .padding(.top, 44)
        .padding(.bottom, 16)
        .frame(width: 212)
        .animation(reduceMotion ? nil : NooksiMotion.container, value: selection)
    }

    private func row(_ section: SettingsSection) -> some View {
        let isSelected = selection == section
        return Button { selection = section } label: {
            HStack(spacing: 10) {
                Image(systemName: section.symbol).font(.system(size: 13, weight: .semibold)).frame(width: 20)
                Text(section.title).font(NooksiTypography.font(size: 13, weight: .semibold)).lineLimit(1)
                Spacer(minLength: 0)
            }
            .foregroundStyle(.white)
            .opacity(isSelected ? 1 : 0.58)
            .padding(.horizontal, 10)
            .frame(height: 34)
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Color.white.opacity(0.15))
                        .matchedGeometryEffect(id: "section", in: namespace)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PremiumPressButtonStyle())
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var detail: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Text(selection.title)
                    .font(NooksiTypography.font(size: 28, weight: .bold))
                    .padding(.leading, 14)
                    .accessibilityAddTraits(.isHeader)
                switch selection {
                case .general: GeneralSettingsView(model: model)
                case .island: IslandSettingsView(model: model, artwork: artwork)
                case .behavior: BehaviorSettingsView(settings: model.settings)
                case .modules: ModuleSettingsView(settings: model.settings)
                case .calendar: CalendarWeatherSettingsView(model: model)
                case .clipboard: ClipboardSettingsView(model: model)
                case .screenshots: ScreenshotSettingsView(model: model)
                case .audio: AudioSettingsView(model: model)
                case .activities: ActivitySettingsView(model: model)
                case .about: AboutSettingsView(model: model)
                }
            }
            .buttonStyle(NooksiPillButtonStyle())
            .frame(maxWidth: 640)
            .padding(.leading, 16)
            .padding(.trailing, 28)
            .padding(.top, 40)
            .padding(.bottom, 32)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
        // A new page starts at its top.
        .id(selection)
        .transition(.opacity)
        .animation(reduceMotion ? nil : NooksiMotion.content, value: selection)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct SettingsWindowConfigurator: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        DispatchQueue.main.async { configure(view.window) }
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        DispatchQueue.main.async { configure(view.window) }
    }

    private func configure(_ window: NSWindow?) {
        guard let window else { return }
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.styleMask.insert(.fullSizeContentView)
        window.backgroundColor = .black
        window.isMovableByWindowBackground = true
    }
}

private struct GeneralSettingsView: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var settings: AppSettingsStore
    @State private var loginEnabled = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    init(model: AppModel) {
        self.model = model
        _settings = ObservedObject(wrappedValue: model.settings)
    }

    var body: some View {
        SettingsCard("Start") {
            SettingsToggle("Beim Anmelden starten", isOn: Binding(get: { loginEnabled }, set: { setLogin($0) }))
            if let loginError { SettingsWarning(verbatim: loginError) }
            SettingsMenu("Startseite", selection: $settings.preferredModule, options: NotchModule.allCases.map { ($0, $0.title) })
        }

        SettingsCard("Bildschirm") {
            SettingsMenu("Bevorzugtes Display", selection: $settings.displayTarget, options: [
                (.automatic, String(localized: "Automatisch")), (.main, String(localized: "Hauptdisplay")),
                (.builtIn, String(localized: "Internes Display")), (.pointer, String(localized: "Unter Mauszeiger"))
            ])
            SettingsToggle("Auf aktivem Display öffnen", isOn: $settings.openOnActiveDisplay)
        }

        SettingsCard("Tastatur") {
            SettingsMenu("Globaler Shortcut", selection: $settings.globalShortcut, options: GlobalShortcutChoice.allCases.map { ($0, $0.title) })
            SettingsRow("Shortcut-Status") {
                HStack(spacing: 10) {
                    Label(
                        model.globalHotKeyStatus == .active ? "Bereit" : "Konflikt erkannt",
                        systemImage: model.globalHotKeyStatus == .active ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"
                    )
                    .font(NooksiTypography.font(size: 12, weight: .semibold))
                    .foregroundStyle(model.globalHotKeyStatus == .active ? Color.green : Color.orange)
                    Button("Notch testen") { model.send(.shortcut) }
                }
            }
            if model.globalHotKeyStatus == .conflict {
                SettingsWarning("Dieser Shortcut wird bereits von macOS oder einer anderen App verwendet. Wähle eine Alternative.")
            }
        }
    }

    private func setLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginEnabled = enabled; loginError = nil
        } catch {
            loginEnabled = SMAppService.mainApp.status == .enabled
            loginError = error.localizedDescription
        }
    }
}

extension NotchAccessory {
    var title: String {
        switch self {
        case .none: String(localized: "Nichts")
        case .waveform: String(localized: "Wellenform")
        case .cover: String(localized: "Cover")
        case .playPause: String(localized: "Play/Pause")
        case .next: String(localized: "Nächster Titel")
        case .agenda: String(localized: "Nächster Termin")
        case .weather: String(localized: "Wetter")
        case .timer: String(localized: "Timer")
        }
    }
}

private struct IslandSettingsView: View {
    private enum Size: CaseIterable { case compact, normal, spacious }

    @ObservedObject var model: AppModel
    @ObservedObject private var settings: AppSettingsStore
    let artwork: ResolvedArtwork

    init(model: AppModel, artwork: ResolvedArtwork) {
        self.model = model
        self.artwork = artwork
        _settings = ObservedObject(wrappedValue: model.settings)
    }

    var body: some View {
        let display = settings.displaySettings
        IslandPreview(model: model, artwork: artwork)

        SettingsCard(footer: notchFooter) {
            SettingsRow("Notch dieses Displays") {
                NooksiSegments(values: NotchMode.allCases, selection: $settings.displaySettings.notchMode) { mode in
                    switch mode {
                    case .automatic: String(localized: "Automatisch")
                    case .physical: String(localized: "Echte Notch")
                    case .artificial: String(localized: "Ohne Notch")
                    }
                }
                .frame(width: 310)
            }
        }

        if model.currentDisplayHasPhysicalNotch {
            SettingsCard("Neben der Notch", footer: "Geschlossen bleibt nooksi genau so hoch wie die Notch. Eine Seite, die gerade nichts zu zeigen hat, gibt ihren Platz frei. Alles andere öffnet sich, wenn du die Notch berührst.") {
                SettingsMenu("Links", selection: $settings.displaySettings.notchAccessories.leading, options: accessories)
                SettingsMenu("Rechts", selection: $settings.displaySettings.notchAccessories.trailing, options: accessories)
                SettingsRow("Anordnung") {
                    Button("Seiten tauschen") {
                        let sides = settings.displaySettings.notchAccessories
                        settings.displaySettings.notchAccessories = .init(leading: sides.trailing, trailing: sides.leading)
                    }
                    .disabled(display.notchAccessories.leading == display.notchAccessories.trailing)
                }
            }
        } else {
            SettingsCard("Geschlossene Insel", footer: "Wenn sie unsichtbar ist, bleibt der Hover- und Klickbereich oben am Bildschirm aktiv.") {
                SettingsToggle("Sichtbar", isOn: $settings.displaySettings.artificialNotchVisible)
                SettingsMenu("Inhalt", selection: $settings.displaySettings.ambientNotchMode, options: AmbientNotchMode.allCases.map { ($0, $0.title) })
                SettingsRow("Form") {
                    NooksiSegments(values: ArtificialShape.allCases, selection: $settings.displaySettings.artificialShape) { shape in
                        switch shape {
                        case .notch: String(localized: "Notch")
                        case .island: String(localized: "Insel")
                        case .pill: String(localized: "Pill")
                        }
                    }
                    .frame(width: 230)
                }
                SettingsSlider("Breite", value: $settings.displaySettings.artificialNotchWidth, in: 140...420)
                SettingsToggle("Höhe an Menüleiste anpassen", isOn: $settings.displaySettings.matchesMenuBar)
                if !display.matchesMenuBar { SettingsSlider("Höhe", value: $settings.displaySettings.idleHeight, in: 0...44) }
            }
        }

        // macOS itself keeps the menu bar clear of a real housing.
        if !(display.notchMode == .automatic && model.currentDisplayHasPhysicalNotch) {
            SettingsCard("Menüleiste", footer: "Symbole, die unter der Notch lägen, stehen dann links davon. Reicht der Platz nicht, blendet macOS sie aus.") {
                SettingsToggle("Menüleisten-Symbole ausweichen lassen", isOn: $settings.menuBarAvoidsIsland)
            }
        }

        if !model.currentDisplayHasPhysicalNotch {
            SettingsCard(footer: "Reichen die Menüs einer App bis unter die Insel, wird sie links schmaler. nooksi liest dafür nur die Position der Menüs und braucht die Freigabe „Bedienungshilfen“.") {
                SettingsToggle("App-Menüs ausweichen", isOn: $settings.islandAvoidsMenus)
                if settings.islandAvoidsMenus, !model.isAccessibilityTrusted {
                    SettingsRow("Freigabe") { Button("Erteilen …") { model.requestAccessibility() } }
                    SettingsWarning("Die Freigabe fehlt noch. Steht nooksi nach einem Update schon in der Liste, entferne den Eintrag und füge ihn neu hinzu.")
                }
            }
        }

        SettingsCard("Geöffnete Insel") {
            SettingsRow("Größenprofil") {
                NooksiSegments(values: Size.allCases, selection: size) { size in
                    switch size {
                    case .compact: String(localized: "Eng")
                    case .normal: String(localized: "Ausgewogen")
                    case .spacious: String(localized: "Weit")
                    }
                }
                .frame(width: 310)
            }
            SettingsSlider("Eckenradius", value: $settings.displaySettings.cornerRadius, in: 14...38)
            SettingsSlider("Schultern", value: $settings.displaySettings.shoulderWidth, in: 8...42)
            SettingsSlider("Tiefe", value: $settings.displaySettings.shoulderDepth, in: 4...28)
            SettingsRow("Aussehen") { Button("Zurücksetzen") { settings.resetAppearance() } }
        }
    }

    private var accessories: [(value: NotchAccessory, name: String)] { NotchAccessory.allCases.map { ($0, $0.title) } }

    private var notchFooter: LocalizedStringKey {
        switch settings.displaySettings.notchMode {
        case .automatic:
            model.currentDisplayHasPhysicalNotch
                ? "Auf diesem Display wurde eine echte Notch erkannt. nooksi fügt sich links und rechts an."
                : "Auf diesem Display wurde keine Notch erkannt. nooksi zeichnet eine eigene Insel."
        case .physical: "nooksi fügt sich links und rechts an die Notch an. Ohne echte Notch siehst du dazwischen eine schwarze Fläche."
        case .artificial: "nooksi zeichnet eine eigene Insel. Eine echte Notch würde deren Mitte verdecken."
        }
    }

    private var size: Binding<Size> {
        Binding(get: {
            let width = settings.displaySettings.expandedWidth
            return width < 570 ? .compact : width > 690 ? .spacious : .normal
        }, set: { value in
            var copy = settings.displaySettings
            switch value {
            case .compact: copy.expandedWidth = 540; copy.expandedHeight = 212
            case .normal: copy.expandedWidth = 640; copy.expandedHeight = 222
            case .spacious: copy.expandedWidth = 740; copy.expandedHeight = 250
            }
            settings.displaySettings = copy
        })
    }
}

private struct BehaviorSettingsView: View {
    @ObservedObject var settings: AppSettingsStore

    var body: some View {
        SettingsCard("Öffnen") {
            SettingsToggle("Bei Hover öffnen", isOn: $settings.hoverEnabled)
            SettingsSlider("Hover-Verzögerung", value: $settings.hoverDelay, in: 0...0.8, format: Self.seconds(2))
                .disabled(!settings.hoverEnabled)
            SettingsToggle("Bei Klick öffnen", isOn: $settings.clickEnabled)
            SettingsSlider("Aktivierungszone", value: $settings.displaySettings.activationHeight, in: 4...40) { "\(Int($0.rounded())) px" }
        }
        SettingsCard("Schließen") {
            SettingsSlider("Automatisch schließen", value: $settings.autoCloseDelay, in: 1...15, format: Self.seconds(1))
            SettingsToggle("Pin-Funktion anzeigen", detail: "Hält die geöffnete Insel offen, bis du sie löst.", isOn: $settings.pinEnabled)
        }
    }

    private static func seconds(_ digits: Int) -> (Double) -> String {
        { $0.formatted(.number.precision(.fractionLength(digits))) + " s" }
    }
}

private struct ModuleSettingsView: View {
    @ObservedObject var settings: AppSettingsStore

    var body: some View {
        SettingsCard("Reihenfolge", footer: "Ziehe Einträge oder nutze die Pfeile, um ihre Reihenfolge zu ändern. Mindestens eine Seite bleibt eingeschaltet.") {
            ForEach(Array(settings.modules.enumerated()), id: \.element.id) { index, module in
                let page = Self.page(module.id)
                HStack(spacing: 12) {
                    Image(systemName: page.symbol).font(.system(size: 14, weight: .semibold)).frame(width: 24)
                        .opacity(module.isEnabled ? 1 : 0.4)
                    Text(page.title).font(NooksiTypography.font(size: 13, weight: .semibold))
                        .opacity(module.isEnabled ? 1 : 0.5)
                    Spacer(minLength: 12)
                    HStack(spacing: 2) {
                        arrow("chevron.up", label: "Nach oben bewegen", isEnabled: index > 0) { move(index, -1) }
                        arrow("chevron.down", label: "Nach unten bewegen", isEnabled: index < settings.modules.count - 1) { move(index, 1) }
                    }
                    Toggle(isOn: Binding(get: { module.isEnabled }, set: { value in settings.updateModule(module.id) { $0.isEnabled = value } })) {
                        Text(page.title)
                    }
                    .toggleStyle(NooksiSwitchStyle())
                    .disabled(module.isEnabled && settings.modules.filter(\.isEnabled).count == 1)
                }
                .padding(.horizontal, 14)
                .frame(height: 50)
                .contentShape(Rectangle())
                .draggable(module.id.rawValue)
                .dropDestination(for: String.self) { values, _ in
                    guard let source = values.first.flatMap(FeatureModuleID.init(rawValue:)) else { return false }
                    withAnimation(NooksiMotion.container) { move(source, before: module.id) }
                    return true
                }
            }
        }
        Button("Standardreihenfolge wiederherstellen") { withAnimation(NooksiMotion.container) { settings.resetModules() } }
            .padding(.leading, 14)
    }

    private func arrow(_ symbol: String, label: LocalizedStringKey, isEnabled: Bool, action: @escaping () -> Void) -> some View {
        Button { withAnimation(NooksiMotion.container) { action() } } label: { Image(systemName: symbol).font(.system(size: 11, weight: .bold)).quietSymbol() }
            .buttonStyle(NooksiIconButtonStyle(role: .tertiary))
            .opacity(isEnabled ? 1 : 0.35)
            .disabled(!isEnabled)
            .help(label)
            .accessibilityLabel(label)
    }

    private func move(_ index: Int, _ delta: Int) {
        guard settings.modules.indices.contains(index + delta) else { return }
        settings.modules.swapAt(index, index + delta)
    }

    private func move(_ source: FeatureModuleID, before target: FeatureModuleID) {
        guard source != target,
              let from = settings.modules.firstIndex(where: { $0.id == source }),
              let to = settings.modules.firstIndex(where: { $0.id == target }) else { return }
        settings.moveModules(from: IndexSet(integer: from), to: to)
    }

    private static func page(_ id: FeatureModuleID) -> NotchModule {
        switch id {
        case .media: .media
        case .files: .shelf
        case .screenshots: .screenshots
        case .agenda: .agenda
        }
    }
}

private struct CalendarWeatherSettingsView: View {
    @ObservedObject private var settings: AppSettingsStore
    @ObservedObject private var calendar: CalendarService
    @ObservedObject private var weather: WeatherService

    init(model: AppModel) {
        _settings = ObservedObject(wrappedValue: model.settings)
        _calendar = ObservedObject(wrappedValue: model.calendar)
        _weather = ObservedObject(wrappedValue: model.weather)
    }

    var body: some View {
        SettingsCard("Kalender") {
            SettingsRow("Zugriff", detail: "Kalender bleibt ausschließlich lesbar") {
                Button(calendar.access == .available ? "Kalender öffnen" : "Kalender verbinden") {
                    switch calendar.access {
                    case .available: calendar.openCalendar()
                    case .notDetermined: Task { await calendar.requestAccess() }
                    default: calendar.openPrivacy()
                    }
                }
            }
            SettingsToggle("Terminhinweise", isOn: $settings.agenda.automaticHints)
            SettingsMenu("Vorlauf", selection: $settings.agenda.leadMinutes, options: [5, 10, 15, 30].map { ($0, "\($0) min") })
                .disabled(!settings.agenda.automaticHints)
        }

        if !calendar.calendars.isEmpty {
            SettingsCard("Angezeigte Kalender") {
                ForEach(calendar.calendars) { item in
                    SettingsRow(text: Text(verbatim: item.title)) {
                        HStack(spacing: 12) {
                            Circle().fill(Color(rgb: item.color)).frame(width: 8, height: 8)
                            Toggle(isOn: isShown(item)) { Text(verbatim: item.title) }.toggleStyle(NooksiSwitchStyle())
                        }
                    }
                }
                SettingsRow("Auswahl") {
                    Button("Alle Kalender verwenden") { settings.agenda.selectedCalendarIDs = nil }
                        .disabled(settings.agenda.selectedCalendarIDs == nil)
                }
            }
        }

        SettingsCard("Wetter", footer: "Daten von Open-Meteo.com. Dafür wird nur dein auf etwa 10 km gerundeter Standort übertragen.") {
            SettingsToggle("Wetter anzeigen", isOn: $settings.weather.isEnabled)
            if settings.weather.isEnabled {
                SettingsRow("Status") {
                    if let current = weather.current {
                        SettingsValue("\(current.temperatureText) · \(current.description)")
                    } else if weather.authorization == .notDetermined {
                        Button("Standort freigeben") { weather.requestAccess() }
                    } else if !WeatherService.isAuthorized(weather.authorization) {
                        Button("Ortungsdienste öffnen") {
                            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices") {
                                NSWorkspace.shared.open(url)
                            }
                        }
                    } else {
                        SettingsValue(String(localized: "Wird geladen …"))
                    }
                }
            }
        }
    }

    private func isShown(_ item: AgendaCalendar) -> Binding<Bool> {
        Binding(get: { settings.agenda.selectedCalendarIDs?.contains(item.id) ?? true }, set: { shown in
            var selected = settings.agenda.selectedCalendarIDs ?? calendar.calendars.map(\.id)
            selected.removeAll { $0 == item.id }
            if shown { selected.append(item.id) }
            settings.agenda.selectedCalendarIDs = selected
        })
    }
}

private struct ClipboardSettingsView: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var settings: AppSettingsStore
    @ObservedObject private var clipboard: ClipboardStore

    init(model: AppModel) {
        _settings = ObservedObject(wrappedValue: model.settings)
        _clipboard = ObservedObject(wrappedValue: model.clipboard)
        self.model = model
    }

    var body: some View {
        SettingsCard("Verlauf", footer: "Text, Bilder und Dateien bleiben auf diesem Mac.") {
            SettingsToggle("Lokalen Verlauf aktivieren", isOn: $settings.clipboardHistoryEnabled)
            SettingsToggle("Beim Kopieren kurz einblenden", isOn: $settings.showsClipboardFeedback)
                .disabled(!settings.clipboardHistoryEnabled)
            SettingsRow("Gespeichert") {
                HStack(spacing: 12) {
                    SettingsValue(String(format: String(localized: "%lld von %lld"), clipboard.entries.count, ClipboardStore.maximumEntryCount))
                    Button("Löschen") { clipboard.clear() }.disabled(clipboard.entries.isEmpty)
                }
            }
        }
        SettingsCard("Tastatur") {
            SettingsMenu("Zwischenablage öffnen", selection: $settings.clipboardShortcut, options: ClipboardShortcutChoice.allCases.map { ($0, $0.title) })
                .disabled(!settings.module(.files).isEnabled)
            if model.hasClipboardHotKeyConflict {
                SettingsWarning("Dieser Shortcut wird bereits von macOS oder einer anderen App verwendet. Wähle eine Alternative.")
            }
        }
        SettingsCard("Passwörter") {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "lock.fill").font(.system(size: 15, weight: .semibold)).frame(width: 24)
                Text("Was du in „Passwörter“ oder einem anderen bekannten Passwortmanager kopierst, nimmt nooksi nicht auf. Das gilt auch für vertraulich markierte Inhalte und von Apple vorgeschlagene Passwörter.")
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .font(NooksiTypography.content(size: 13))
            .foregroundStyle(PremiumDesignTokens.secondary)
            .padding(14)
        }
    }
}

private struct ScreenshotSettingsView: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var settings: AppSettingsStore

    init(model: AppModel) {
        self.model = model
        _settings = ObservedObject(wrappedValue: model.settings)
    }

    var body: some View {
        if let error = model.screenshotError {
            SettingsCard("Berechtigung") {
                SettingsWarning(verbatim: error)
                SettingsRow("Bildschirmaufnahme") { Button("Einstellungen öffnen") { model.openScreenRecordingSettings() } }
            }
        }

        SettingsCard("Aufnahme", footer: "Das Kamera-Symbol in der geöffneten Insel startet die Standard-Aufnahme, ein Rechtsklick zeigt die anderen.") {
            SettingsRow("Standard-Aufnahme") {
                NooksiSegments(values: ScreenshotCaptureMode.allCases, selection: $settings.screenshots.defaultMode, title: \.title)
                    .frame(width: 270)
            }
            SettingsRow("Testaufnahme") {
                HStack(spacing: 6) {
                    ForEach(ScreenshotCaptureMode.allCases) { mode in
                        Button(mode.title) { model.captureScreenshot(mode) }
                    }
                }
            }
        }

        SettingsCard("Speichern") {
            SettingsToggle("Automatisch in Ablage übernehmen", isOn: $settings.screenshots.addToShelf)
            SettingsToggle("In Zwischenablage kopieren", isOn: $settings.screenshots.copyToClipboard)
            SettingsToggle("Neue macOS-Screenshots beobachten", isOn: $settings.autoCollectScreenshots)
            SettingsRow("Zielordner") {
                HStack(spacing: 12) {
                    SettingsValue(settings.screenshots.destinationPath ?? String(localized: "Bilder"))
                    Button("Auswählen …") { chooseDestination() }
                }
            }
            SettingsSlider("Vorschauzeit", value: $settings.screenshots.previewDuration, in: 2...15) { "\(Int($0.rounded())) s" }
        }

        SettingsCard("Kurzbefehle") {
            SettingsMenu("Bereich", selection: $settings.screenshots.areaShortcutKeyCode, options: [(18, "⌃⌥⌘1"), (21, "⌃⌥⌘4")])
            SettingsMenu("Fenster", selection: $settings.screenshots.windowShortcutKeyCode, options: [(19, "⌃⌥⌘2"), (23, "⌃⌥⌘5")])
            SettingsMenu("Bildschirm", selection: $settings.screenshots.displayShortcutKeyCode, options: [(20, "⌃⌥⌘3"), (22, "⌃⌥⌘6")])
        }
    }

    private func chooseDestination() {
        let panel = NSOpenPanel(); panel.canChooseFiles = false; panel.canChooseDirectories = true; panel.allowsMultipleSelection = false
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            Task { @MainActor in settings.screenshots.destinationPath = url.path }
        }
    }
}

private struct AudioSettingsView: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var settings: AppSettingsStore

    init(model: AppModel) {
        self.model = model
        _settings = ObservedObject(wrappedValue: model.settings)
    }

    var body: some View {
        SettingsCard("Aktuelle Ausgabe", footer: model.systemAudio.canSetVolume ? nil : "Dieses Ausgabegerät unterstützt keine softwareseitige Lautstärkeregelung.") {
            SettingsRow("Ausgabegerät") {
                Label(model.systemAudio.deviceName, systemImage: model.systemAudio.transport.symbol)
                    .foregroundStyle(PremiumDesignTokens.secondary)
            }
            SettingsSlider("Lautstärke", value: Binding(get: { model.systemVolume }, set: { model.setSystemVolume($0) }), in: 0...1) {
                "\(Int(($0 * 100).rounded())) %"
            }
            .disabled(!model.systemAudio.canSetVolume)
        }
        SettingsCard("In der Übersicht", footer: "Änderungen der Lautstärke zeigt macOS selbst an.") {
            SettingsToggle("Lautstärkeregler", isOn: $settings.audio.isEnabled)
            SettingsToggle("Stummschalten per Klick aufs Symbol", isOn: $settings.audio.showMute).disabled(!settings.audio.isEnabled)
            SettingsToggle("Audioausgabeauswahl anzeigen", isOn: $settings.audio.showOutputPicker).disabled(!settings.audio.isEnabled)
        }
    }
}

private struct ActivitySettingsView: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var settings: AppSettingsStore
    @ObservedObject private var center: ActivityCenter

    init(model: AppModel) {
        self.model = model
        _settings = ObservedObject(wrappedValue: model.settings)
        _center = ObservedObject(wrappedValue: model.activities)
    }

    var body: some View {
        SettingsCard("Hinweise") {
            SettingsToggle("Systemstatus anzeigen", detail: "Akkustand, Laden und Wechsel der Audioausgabe", isOn: $settings.audio.showsSystemStatus)
            SettingsToggle("Ton beim Timer-Ende", isOn: $settings.playsTimerSound)
            SettingsToggle("Timer zusätzlich in der Menüleiste anzeigen", isOn: $settings.mirrorTimersInMenuBar)
        }
        SettingsCard("Verlauf") {
            SettingsRow("Aktuell aktiv", value: "\(center.active.count)")
            SettingsRow("Lokaler Verlauf") {
                HStack(spacing: 12) {
                    SettingsValue(String(format: String(localized: "%lld von %lld"), center.history.count, 10))
                    Button("Löschen") { center.clearHistory() }.disabled(center.history.isEmpty)
                }
            }
            SettingsRow("Test") { Button("1-Minuten-Timer starten") { _ = model.startTimer(minutes: 1) } }
        }
    }
}

private struct AboutSettingsView: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var updates: UpdateController
    @State private var confirmingReset = false

    init(model: AppModel) {
        self.model = model
        _updates = ObservedObject(wrappedValue: model.updateController)
    }

    private static func info(_ key: String, fallback: String) -> String {
        Bundle.main.object(forInfoDictionaryKey: key) as? String ?? fallback
    }

    var body: some View {
        SettingsCard {
            HStack(spacing: 16) {
                NooksiAppIconView(size: 64)
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: "nooksi").font(NooksiTypography.font(size: 22, weight: .bold))
                    Text(verbatim: "Version \(Self.info("CFBundleShortVersionString", fallback: "1.0")) (\(Self.info("CFBundleVersion", fallback: "1")))")
                        .foregroundStyle(PremiumDesignTokens.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(14)
            SettingsRow("Bildschirmaufnahme", value: model.screenshotCaptureService.hasPermission() ? String(localized: "Erlaubt") : String(localized: "Nicht erlaubt"))
        }

        if updates.configurationState == .ready {
            SettingsCard("Updates") {
                SettingsRow(text: updateStatus) {
                    Button(updates.pendingVersion == nil ? "Nach Updates suchen …" : "Installieren …") { updates.checkForUpdates() }
                }
                SettingsToggle("Automatisch nach Updates suchen", isOn: $updates.checksAutomatically)
                if updates.checksAutomatically {
                    SettingsToggle("Updates automatisch installieren", detail: "Lädt im Hintergrund und installiert beim Beenden von nooksi", isOn: $updates.installsAutomatically)
                }
            }
        } else {
            SettingsCard { SettingsRow("Updates", value: String(localized: "Im Entwicklungsbuild nicht konfiguriert")) }
        }

        SettingsCard("Datenschutz") {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "lock.shield.fill").font(.system(size: 16, weight: .semibold)).frame(width: 24)
                Text("Einstellungen, Dateien, Termine und Medien bleiben lokal. Nur für das Wetter wird dein ungefährer Standort an Open-Meteo übertragen. Updates kommen von GitHub. Keine Telemetrie.")
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .foregroundStyle(PremiumDesignTokens.secondary)
            .padding(14)
        }

        SettingsCard("Hilfe") {
            SettingsRow("Einrichtungsassistent") { Button("Öffnen …") { model.requestOnboarding() } }
            SettingsRow("Diagnose") { Button("Exportieren …") { model.exportDiagnostics() } }
        }

        SettingsCard(footer: "Dadurch werden alle persönlichen Einstellungen auf die Standardwerte zurückgesetzt.") {
            SettingsRow("Alle Einstellungen") {
                Button("Zurücksetzen …") { confirmingReset = true }.foregroundStyle(.red)
            }
        }
        .alert("Alle Einstellungen zurücksetzen?", isPresented: $confirmingReset) {
            Button("Abbrechen", role: .cancel) {}
            Button("Zurücksetzen", role: .destructive) { model.settings.resetAll() }
        }
    }

    private var updateStatus: Text {
        if let version = updates.pendingVersion { return Text("nooksi \(version) ist da") }
        guard let date = updates.lastCheck else { return Text("Noch nicht nach Updates gesucht") }
        return Text("Zuletzt gesucht: \(date.formatted(date: .abbreviated, time: .shortened))")
    }
}
