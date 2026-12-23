import AppKit
import ServiceManagement
import SwiftUI

private enum SettingsSection: String, CaseIterable, Identifiable {
    case general = "Allgemein"
    case behavior = "Verhalten"
    case appearance = "Erscheinungsbild"
    case modules = "Module"
    case integrations = "Integrationen"
    case about = "Über nooksi"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .general: "gear"
        case .behavior: "cursorarrow.motionlines"
        case .appearance: "paintbrush"
        case .modules: "square.grid.2x2"
        case .integrations: "point.3.connected.trianglepath.dotted"
        case .about: "info.circle"
        }
    }

    var color: Color { PremiumDesignTokens.interactive }
}

struct SettingsView: View {
    @ObservedObject private var model: AppModel
    @State private var selection = SettingsSection.general

    init(model: AppModel) { _model = ObservedObject(wrappedValue: model) }

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    NooksiAppIconView(size: 42)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("nooksi")
                            .font(NooksiTypography.font(size: 18, weight: .bold))
                        Text("Private command surface")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(PremiumDesignTokens.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 16)
                .padding(.top, 18)
                .padding(.bottom, 18)

                ScrollView {
                    VStack(spacing: 7) {
                        ForEach(SettingsSection.allCases) { section in
                            Button {
                                withAnimation(NooksiMotion.content) { selection = section }
                            } label: {
                            HStack(spacing: 10) {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(selection == section ? section.color.opacity(0.18) : PremiumDesignTokens.surface2)
                                    Image(systemName: section.icon)
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(selection == section ? section.color : PremiumDesignTokens.secondary)
                                }
                                .frame(width: 26, height: 26)

                                Text(LocalizedStringKey(section.rawValue))
                                    .font(.system(size: 13, weight: selection == section ? .semibold : .regular))
                                    .lineLimit(1)
                                    .foregroundStyle(selection == section ? PremiumDesignTokens.text : PremiumDesignTokens.secondary)
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 9)
                            .frame(height: 42)
                            .background(
                                selection == section ? PremiumDesignTokens.selectedSurface : PremiumDesignTokens.surface1,
                                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                            )
                            .overlay {
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .stroke(selection == section ? section.color.opacity(0.38) : PremiumDesignTokens.hairline, lineWidth: 0.7)
                            }
                            }
                            .buttonStyle(PremiumPressButtonStyle())
                            .accessibilityAddTraits(selection == section ? .isSelected : [])
                        }
                    }
                    .padding(.horizontal, 12)
                }
                .scrollIndicators(.hidden)

                Spacer(minLength: 12)

                HStack(spacing: 7) {
                    Image(systemName: "lock.fill")
                    Text("Lokal auf diesem Mac")
                }
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(PremiumDesignTokens.text.opacity(PremiumDesignTokens.tertiaryTextOpacity))
                .padding(.bottom, 16)
            }
            .frame(width: 220)
            .background(PremiumDesignTokens.midnightTop.opacity(0.96))

            Rectangle()
                .fill(PremiumDesignTokens.hairline)
                .frame(width: 1)

            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(LocalizedStringKey(selection.rawValue))
                            .font(NooksiTypography.font(size: 25, weight: .bold))
                        Text(detailSubtitle)
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(PremiumDesignTokens.secondary)
                    }
                    Spacer()
                }
                .padding(.horizontal, 28)
                .padding(.top, 22)
                .padding(.bottom, 18)

                Rectangle()
                    .fill(PremiumDesignTokens.hairline)
                    .frame(height: 1)

                Group {
                    switch selection {
                    case .general: GeneralSettingsView(model: model)
                    case .behavior: BehaviorSettingsView(settings: model.settings)
                    case .appearance: AppearanceSettingsView(settings: model.settings)
                    case .modules: ModuleSettingsView(settings: model.settings)
                    case .integrations: IntegrationSettingsView(model: model)
                    case .about: AboutSettingsView(model: model)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .foregroundStyle(PremiumDesignTokens.text)
        .tint(PremiumDesignTokens.interactive)
        .preferredColorScheme(.dark)
        .background {
            ZStack {
                LinearGradient(
                    colors: [PremiumDesignTokens.midnightTop, PremiumDesignTokens.midnightBottom],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                SettingsWindowConfigurator()
                    .frame(width: 0, height: 0)
            }
        }
        .frame(minWidth: 780, minHeight: 580)
    }

    private var detailSubtitle: LocalizedStringKey {
        switch selection {
        case .general: "Wie nooksi startet und wo es erscheint"
        case .behavior: "Öffnen, schließen und direkt reagieren"
        case .appearance: "Deine Notch, live abgestimmt"
        case .modules: "Werkzeuge auswählen und anordnen"
        case .integrations: "Kalender, Capture, Audio und lokale Ereignisse"
        case .about: "Version, Datenschutz und Diagnose"
        }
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

private struct IntegrationSettingsView: View {
    private enum Integration: String, CaseIterable, Identifiable {
        case activities = "Aktivitäten"
        case screenshots = "Capture"
        case audio = "Audio"
        var id: String { rawValue }
    }

    @ObservedObject var model: AppModel
    @State private var selection = Integration.activities

    var body: some View {
        VStack(spacing: 0) {
            NooksiSegments(
                values: Integration.allCases,
                selection: $selection,
                title: { $0.rawValue }
            )
            .frame(maxWidth: 430)
            .padding(.top, 18)
            .padding(.horizontal, 22)

            Group {
                switch selection {
                case .activities: ActivitySettingsView(model: model)
                case .screenshots: ScreenshotSettingsView(model: model)
                case .audio: AudioSettingsView(model: model)
                }
            }
        }
    }
}

private struct NativeSettingsForm<Content: View>: View {
    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        Form { content }
            .formStyle(.grouped)
            .toggleStyle(.switch)
            .controlSize(.regular)
            .scrollContentBackground(.hidden)
            .contentMargins(.horizontal, 26, for: .scrollContent)
            .contentMargins(.vertical, 20, for: .scrollContent)
            .foregroundStyle(PremiumDesignTokens.text)
            .tint(PremiumDesignTokens.interactive)
            .groupBoxStyle(PremiumSettingsGroupBoxStyle())
            .background(Color.clear)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity, alignment: .top)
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
        NativeSettingsForm {
            Section("App") {
                Toggle("Beim Anmelden starten", isOn: loginBinding)
                if let loginError {
                    Label(loginError, systemImage: "exclamationmark.triangle.fill")
                        .font(NooksiTypography.font(.caption))
                        .foregroundStyle(.red)
                }
            }

            Section("Fenster & Anzeige") {
                Picker("Bevorzugtes Display", selection: $settings.displayTarget) {
                    Text("Automatisch").tag(DisplayTarget.automatic)
                    Text("Hauptdisplay").tag(DisplayTarget.main)
                    Text("Internes Display").tag(DisplayTarget.builtIn)
                    Text("Unter Mauszeiger").tag(DisplayTarget.pointer)
                }
                .pickerStyle(.menu)
                Toggle("Auf aktivem Display öffnen", isOn: $settings.openOnActiveDisplay)
            }

            Section("Navigation") {
                Picker("Startmodul", selection: $settings.preferredModule) {
                    Text("Medien").tag(NotchModule.media)
                    Text("Ablage").tag(NotchModule.shelf)
                    Text("Capture").tag(NotchModule.screenshots)
                    Text("Agenda").tag(NotchModule.agenda)
                }
                .pickerStyle(.menu)
                Picker("Globaler Shortcut", selection: $settings.globalShortcut) {
                    ForEach(GlobalShortcutChoice.allCases) { shortcut in
                        Text(shortcut.title).tag(shortcut)
                    }
                }
                .pickerStyle(.menu)
                LabeledContent("Shortcut-Status") {
                    HStack(spacing: 8) {
                        Label(
                            model.globalHotKeyStatus == .active ? "Bereit" : "Konflikt erkannt",
                            systemImage: model.globalHotKeyStatus == .active ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"
                        )
                        .foregroundStyle(model.globalHotKeyStatus == .active ? Color.green : Color.orange)
                        Button("Notch testen") { model.send(.shortcut) }
                    }
                }
                if model.globalHotKeyStatus == .conflict {
                    Text("Dieser Shortcut wird bereits von macOS oder einer anderen App verwendet. Wähle eine Alternative.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var loginBinding: Binding<Bool> {
        Binding(get: { loginEnabled }, set: { setLogin($0) })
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

private struct BehaviorSettingsView: View {
    @ObservedObject var settings: AppSettingsStore
    var body: some View {
        NativeSettingsForm {
            Section("Öffnen & Interaktion") {
                Toggle("Bei Hover öffnen", isOn: $settings.hoverEnabled)
                Toggle("Bei Klick öffnen", isOn: $settings.clickEnabled)
                Toggle("Pin-Funktion anzeigen", isOn: $settings.pinEnabled)
            }

            Section("Timing") {
                LabeledContent("Hover-Verzögerung") {
                    HStack(spacing: 10) {
                        Slider(value: $settings.hoverDelay, in: 0...0.8)
                        Text(settings.hoverDelay, format: .number.precision(.fractionLength(2)))
                            .monospacedDigit()
                            .frame(width: 38, alignment: .trailing)
                    }
                }
                .disabled(!settings.hoverEnabled)

                LabeledContent("Automatisch schließen") {
                    HStack(spacing: 10) {
                        Slider(value: $settings.autoCloseDelay, in: 1...15)
                        Text(String(format: "%.1f s", settings.autoCloseDelay))
                            .monospacedDigit()
                            .frame(width: 48, alignment: .trailing)
                    }
                }
            }

            Section("Aktivierungsbereich") {
                LabeledContent("Aktivierungszone") {
                    HStack(spacing: 10) {
                        Slider(value: displayBinding(\.activationHeight), in: 4...40)
                        Text(String(format: "%.0f px", settings.displaySettings.activationHeight))
                            .monospacedDigit()
                            .frame(width: 48, alignment: .trailing)
                    }
                }
            }
        }
    }

    private func displayBinding(_ keyPath: WritableKeyPath<DisplaySettings, Double>) -> Binding<Double> {
        Binding(get: { settings.displaySettings[keyPath: keyPath] }, set: { value in
            var copy = settings.displaySettings; copy[keyPath: keyPath] = value; settings.displaySettings = copy
        })
    }
}

private struct AppearanceSettingsView: View {
    @ObservedObject var settings: AppSettingsStore
    var body: some View {
        NativeSettingsForm {
            Section("Vorschau") {
                ZStack(alignment: .top) {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color(nsColor: .underPageBackgroundColor))
                    LinearGradient(
                        colors: [Color.accentColor.opacity(0.09), .clear],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                    NotchShape(
                        radius: settings.displaySettings.cornerRadius,
                        shoulderWidth: settings.displaySettings.shoulderWidth,
                        shoulderDepth: settings.displaySettings.shoulderDepth,
                        style: settings.displaySettings.artificialShape
                    )
                    .fill(.black.opacity(settings.displaySettings.opacity))
                    .shadow(
                        color: .black.opacity(settings.displaySettings.shadowStrength),
                        radius: 14,
                        y: 7
                    )
                    .frame(width: 390, height: 105)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 138)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Vorschau der Notch")
            }

            Section("Signature") {
                Text("Schwarz. Weiß. Dezente Artwork-Farbe in der Medienansicht.")
                Picker("Größenprofil", selection: Binding(get: { settings.displaySettings.expandedWidth < 570 ? 0 : settings.displaySettings.expandedWidth > 690 ? 2 : 1 }, set: { value in
                    applyPreset(value == 0 ? .compact : value == 2 ? .spacious : .normal)
                })) {
                    Text("Eng").tag(0)
                    Text("Ausgewogen").tag(1)
                    Text("Weit").tag(2)
                }
                appearanceSlider("Eckenradius", \.cornerRadius, 14...38)
                appearanceSlider("Schultern", \.shoulderWidth, 8...42)
                appearanceSlider("Tiefe", \.shoulderDepth, 4...28)
                Button("Erscheinungsbild zurücksetzen") { settings.resetAppearance() }
            }

            Section("Künstliche Notch") {
                ZStack(alignment: .top) {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color(nsColor: .underPageBackgroundColor))
                    NotchShape(
                        radius: min(max(6, settings.displaySettings.cornerRadius * 0.5), max(1, settings.displaySettings.idleHeight * 0.5)),
                        shoulderWidth: settings.displaySettings.shoulderWidth,
                        shoulderDepth: settings.displaySettings.shoulderDepth,
                        style: settings.displaySettings.artificialShape
                    )
                    .fill(.black.opacity(settings.displaySettings.artificialNotchVisible ? 1 : 0.18))
                    .overlay {
                        if !settings.displaySettings.artificialNotchVisible {
                            NotchShape(
                                radius: min(max(6, settings.displaySettings.cornerRadius * 0.5), max(1, settings.displaySettings.idleHeight * 0.5)),
                                shoulderWidth: settings.displaySettings.shoulderWidth,
                                shoulderDepth: settings.displaySettings.shoulderDepth,
                                style: settings.displaySettings.artificialShape
                            )
                            .stroke(Color.secondary.opacity(0.28), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                        }
                }
                .frame(width: settings.displaySettings.artificialNotchWidth, height: max(1, settings.displaySettings.idleHeight))
                }
                .frame(maxWidth: .infinity)
                .frame(height: 72)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Vorschau der künstlichen Notch")

                Toggle("Sichtbar auf Displays ohne Notch", isOn: artificialNotchVisibleBinding)
                Picker("Inhalt", selection: ambientNotchModeBinding) {
                    ForEach(AmbientNotchMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                Picker("Form", selection: shapeBinding) {
                    Text("Notch").tag(ArtificialShape.notch)
                    Text("Insel").tag(ArtificialShape.island)
                    Text("Pill").tag(ArtificialShape.pill)
                }
                appearanceSlider("Breite", \.artificialNotchWidth, 140...420)
                Toggle("Höhe an Menüleiste anpassen", isOn: Binding(
                    get: { settings.displaySettings.matchesMenuBar },
                    set: { settings.displaySettings.matchesMenuBar = $0 }
                ))
                if !settings.displaySettings.matchesMenuBar { appearanceSlider("Höhe", \.idleHeight, 0...44) }
                Toggle("Menüleisten-Symbole ausweichen lassen", isOn: Binding(
                    get: { settings.menuBarAvoidsIsland },
                    set: { settings.menuBarAvoidsIsland = $0 }
                ))
                Text("Symbole, die unter der Notch lägen, stehen dann links davon. Reicht der Platz nicht, blendet macOS sie aus.")
                    .foregroundStyle(.secondary)
                Text("Wenn sie unsichtbar ist, bleibt der Hover- und Klickbereich oben am Bildschirm aktiv.")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var ambientNotchModeBinding: Binding<AmbientNotchMode> {
        Binding(get: { settings.displaySettings.ambientNotchMode }, set: { value in
            var copy = settings.displaySettings; copy.ambientNotchMode = value; settings.displaySettings = copy
        })
    }

    private var artificialNotchVisibleBinding: Binding<Bool> {
        Binding(get: { settings.displaySettings.artificialNotchVisible }, set: { value in
            var copy = settings.displaySettings; copy.artificialNotchVisible = value; settings.displaySettings = copy
        })
    }

    private var shapeBinding: Binding<ArtificialShape> {
        Binding(get: { settings.displaySettings.artificialShape }, set: { value in
            var copy = settings.displaySettings; copy.artificialShape = value; settings.displaySettings = copy
        })
    }

    private func appearanceSlider(_ title: String, _ keyPath: WritableKeyPath<DisplaySettings, Double>, _ range: ClosedRange<Double>) -> some View {
        LabeledContent(title) {
            HStack(spacing: 10) {
                Slider(value: Binding(get: { settings.displaySettings[keyPath: keyPath] }, set: { value in
                    var copy = settings.displaySettings
                    copy[keyPath: keyPath] = value
                    settings.displaySettings = copy
                }), in: range)
                Text(settings.displaySettings[keyPath: keyPath], format: .number.precision(.fractionLength(0)))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(width: 46, alignment: .trailing)
            }
        }
    }

    private enum Preset { case compact, normal, spacious }
    private func applyPreset(_ preset: Preset) {
        var copy = settings.displaySettings
        switch preset {
        case .compact:
            copy.expandedWidth = 540; copy.expandedHeight = 212
        case .normal:
            copy.expandedWidth = 640; copy.expandedHeight = 222
        case .spacious:
            copy.expandedWidth = 740; copy.expandedHeight = 250
        }
        settings.displaySettings = copy
    }
}

private struct ModuleSettingsView: View {
    @ObservedObject var settings: AppSettingsStore
    var body: some View {
        NativeSettingsForm {
            Section {
                ForEach(Array(settings.modules.enumerated()), id: \.element.id) { index, module in
                    HStack(spacing: 12) {
                        Image(systemName: moduleIcon(module.id))
                            .symbolRenderingMode(.hierarchical)
                            .foregroundStyle(Color.accentColor)
                            .frame(width: 22)

                        Text(moduleName(module.id))
                        Spacer(minLength: 12)

                        ControlGroup {
                            Button { move(index, -1) } label: {
                                Image(systemName: "chevron.up")
                            }
                            .disabled(index == 0)
                            .accessibilityLabel("Nach oben bewegen")

                            Button { move(index, 1) } label: {
                                Image(systemName: "chevron.down")
                            }
                            .disabled(index == settings.modules.count - 1)
                            .accessibilityLabel("Nach unten bewegen")
                        }

                        Toggle("", isOn: moduleBinding(module.id, \.isEnabled))
                            .disabled(module.isEnabled && settings.modules.filter(\.isEnabled).count == 1)
                            .labelsHidden()
                            .accessibilityLabel("\(moduleName(module.id)) aktivieren")
                    }
                    .contentShape(Rectangle())
                    .draggable(module.id.rawValue)
                    .dropDestination(for: String.self) { values, _ in
                        guard let raw = values.first,
                              let source = FeatureModuleID(rawValue: raw) else { return false }
                        moveModule(source, before: module.id)
                        return true
                    }
                }
            } header: {
                Text("Icon-Leiste")
            } footer: {
                Text("Alle aktivierten Module sind jederzeit über die Icon-Leiste erreichbar. Ziehe Einträge oder nutze die Pfeile, um ihre Reihenfolge zu ändern.")
            }

            Section {
                Button("Standardreihenfolge wiederherstellen") { settings.resetModules() }
            }
        }
    }

    private func moduleBinding(_ id: FeatureModuleID, _ keyPath: WritableKeyPath<FeatureModuleConfiguration, Bool>) -> Binding<Bool> {
        Binding(get: { settings.module(id)[keyPath: keyPath] }, set: { value in settings.updateModule(id) { $0[keyPath: keyPath] = value } })
    }
    private func move(_ index: Int, _ delta: Int) {
        let destination = index + delta
        guard settings.modules.indices.contains(destination) else { return }
        var copy = settings.modules; copy.swapAt(index, destination); settings.modules = copy
    }
    private func moveModule(_ source: FeatureModuleID, before target: FeatureModuleID) {
        guard source != target,
              let sourceIndex = settings.modules.firstIndex(where: { $0.id == source }),
              let targetIndex = settings.modules.firstIndex(where: { $0.id == target }) else { return }
        var copy = settings.modules
        let item = copy.remove(at: sourceIndex)
        let adjustedTarget = sourceIndex < targetIndex ? targetIndex - 1 : targetIndex
        copy.insert(item, at: adjustedTarget)
        settings.modules = copy
    }
    private func moduleName(_ id: FeatureModuleID) -> String {
        switch id { case .media: "Medien"; case .files: "Dateien"; case .screenshots: "Capture"; case .agenda: "Agenda" }
    }
    private func moduleIcon(_ id: FeatureModuleID) -> String {
        switch id { case .media: "play.fill"; case .files: "tray.full"; case .screenshots: "camera"; case .agenda: "calendar" }
    }
}

private struct WeatherSettingsSection: View {
    @ObservedObject private var settings: AppSettingsStore
    @ObservedObject private var weather: WeatherService

    init(model: AppModel) {
        _settings = ObservedObject(wrappedValue: model.settings)
        _weather = ObservedObject(wrappedValue: model.weather)
    }

    var body: some View {
        Section {
            Toggle("Wetter anzeigen", isOn: $settings.weather.isEnabled)
            if settings.weather.isEnabled {
                LabeledContent("Status") {
                    if let current = weather.current {
                        Text("\(current.temperatureText) · \(current.description)").foregroundStyle(.secondary)
                    } else if weather.authorization == .notDetermined {
                        Button("Standort freigeben") { weather.requestAccess() }
                    } else if !WeatherService.isAuthorized(weather.authorization) {
                        Button("Ortungsdienste öffnen") {
                            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices") {
                                NSWorkspace.shared.open(url)
                            }
                        }
                    } else {
                        Text("Wird geladen …").foregroundStyle(.secondary)
                    }
                }
            }
        } header: {
            Text("Wetter")
        } footer: {
            Text("Daten von Open-Meteo.com. Dafür wird nur dein auf etwa 10 km gerundeter Standort übertragen.")
        }
    }
}

private struct ActivitySettingsView: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var center: ActivityCenter
    @ObservedObject private var clipboard: ClipboardStore

    init(model: AppModel) {
        self.model = model
        _center = ObservedObject(wrappedValue: model.activities)
        _clipboard = ObservedObject(wrappedValue: model.clipboard)
    }

    var body: some View {
        NativeSettingsForm {
            AgendaSettingsView(model: model)
            WeatherSettingsSection(model: model)
            Section("Live Activities") {
                Toggle("Systemstatus anzeigen", isOn: Binding(get: { model.settings.audio.showHUD }, set: { model.settings.audio.showHUD = $0 }))
                Toggle("Timer zusätzlich in der Menüleiste anzeigen", isOn: Binding(
                    get: { model.settings.mirrorTimersInMenuBar },
                    set: { model.settings.mirrorTimersInMenuBar = $0 }
                ))
                Text("Die Notch bleibt die Hauptoberfläche. Laufende Timer können optional in der macOS-Menüleiste gespiegelt werden.")
                    .font(NooksiTypography.font(.caption))
                    .foregroundStyle(.secondary)

                LabeledContent("Aktuell aktiv") {
                    Text("\(center.active.count)").monospacedDigit().foregroundStyle(.secondary)
                }
                LabeledContent("Lokaler Verlauf") {
                    HStack {
                        Text("\(center.history.count) von 10").monospacedDigit().foregroundStyle(.secondary)
                        Button("Löschen", role: .destructive) { center.clearHistory() }
                            .disabled(center.history.isEmpty)
                    }
                }
                LabeledContent("Test") {
                    Button("1-Minuten-Timer starten") { _ = model.startTimer(minutes: 1) }
                }
            }

            Section {
                Toggle("Lokalen Verlauf aktivieren", isOn: Binding(
                    get: { model.settings.clipboardHistoryEnabled },
                    set: { model.settings.clipboardHistoryEnabled = $0 }
                ))
                Toggle("Beim Kopieren kurz einblenden", isOn: Binding(
                    get: { model.settings.showsClipboardFeedback },
                    set: { model.settings.showsClipboardFeedback = $0 }
                ))
                .disabled(!model.settings.clipboardHistoryEnabled)
                LabeledContent("Gespeichert") {
                    Text("\(clipboard.entries.count) von 25").monospacedDigit().foregroundStyle(.secondary)
                }
                Button("Zwischenablage-Verlauf löschen", role: .destructive) { clipboard.clear() }
                    .disabled(clipboard.entries.isEmpty)
            } header: {
                Text("Zwischenablage")
            } footer: {
                Text("Text, Bilder und Dateien bleiben auf diesem Mac. Als vertraulich oder temporär markierte Inhalte werden nicht gespeichert.")
            }

            Section("Einrichtung") {
                Button("Einrichtungsassistent erneut öffnen …") { model.requestOnboarding() }
            }
        }
    }
}

private struct ScreenshotSettingsView: View {
    @ObservedObject var model: AppModel
    var body: some View {
        NativeSettingsForm {
            Section("Aufnahme") {
                Picker("Standard-Aufnahme", selection: screenshotBinding(\.defaultMode)) {
                    Text("Bereich").tag(ScreenshotCaptureMode.area)
                    Text("Fenster").tag(ScreenshotCaptureMode.window)
                    Text("Bildschirm").tag(ScreenshotCaptureMode.display)
                }
                .pickerStyle(.segmented)

                LabeledContent("Testaufnahme") {
                    ControlGroup {
                        Button { model.captureScreenshot(.area) } label: {
                            Label("Bereich", systemImage: "viewfinder")
                        }
                        Button { model.captureScreenshot(.window) } label: {
                            Label("Fenster", systemImage: "macwindow")
                        }
                        Button { model.captureScreenshot(.display) } label: {
                            Label("Bildschirm", systemImage: "display")
                        }
                    }
                    .labelStyle(.iconOnly)
                }
            }

            Section("Speichern") {
                Toggle("Automatisch in Ablage übernehmen", isOn: screenshotBinding(\.addToShelf))
                Toggle("In Zwischenablage kopieren", isOn: screenshotBinding(\.copyToClipboard))
                Toggle("Neue macOS-Screenshots beobachten", isOn: Binding(
                    get: { model.settings.autoCollectScreenshots },
                    set: { model.settings.autoCollectScreenshots = $0 }
                ))
                LabeledContent("Zielordner") {
                    HStack(spacing: 10) {
                        Text(model.settings.screenshots.destinationPath ?? "Bilder")
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Button("Auswählen …") { chooseDestination() }
                    }
                }
                LabeledContent("Vorschauzeit") {
                    HStack(spacing: 10) {
                        Slider(value: screenshotBinding(\.previewDuration), in: 2...15)
                        Text(String(format: "%.0f s", model.settings.screenshots.previewDuration))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .frame(width: 38, alignment: .trailing)
                    }
                }
            }

            Section("Kurzbefehle") {
                Picker("Bereich-Shortcut", selection: screenshotBinding(\.areaShortcutKeyCode)) {
                    Text("⌃⌥⌘1").tag(UInt32(18))
                    Text("⌃⌥⌘4").tag(UInt32(21))
                }
                .pickerStyle(.menu)
                Picker("Fenster-Shortcut", selection: screenshotBinding(\.windowShortcutKeyCode)) {
                    Text("⌃⌥⌘2").tag(UInt32(19))
                    Text("⌃⌥⌘5").tag(UInt32(23))
                }
                .pickerStyle(.menu)
                Picker("Bildschirm-Shortcut", selection: screenshotBinding(\.displayShortcutKeyCode)) {
                    Text("⌃⌥⌘3").tag(UInt32(20))
                    Text("⌃⌥⌘6").tag(UInt32(22))
                }
                .pickerStyle(.menu)
            }

            if let error = model.screenshotError {
                Section("Berechtigung") {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .font(NooksiTypography.font(.caption))
                        .foregroundStyle(.red)
                    Button("Bildschirmaufnahme-Einstellungen öffnen") {
                        model.openScreenRecordingSettings()
                    }
                }
            }
        }
    }
    private func screenshotBinding<Value>(_ keyPath: WritableKeyPath<ScreenshotSettings, Value>) -> Binding<Value> {
        Binding(get: { model.settings.screenshots[keyPath: keyPath] }, set: { value in var copy = model.settings.screenshots; copy[keyPath: keyPath] = value; model.settings.screenshots = copy })
    }
    private func chooseDestination() {
        let panel = NSOpenPanel(); panel.canChooseFiles = false; panel.canChooseDirectories = true; panel.allowsMultipleSelection = false
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            Task { @MainActor in
                var copy = model.settings.screenshots; copy.destinationPath = url.path; model.settings.screenshots = copy
            }
        }
    }
}

private struct AudioSettingsView: View {
    @ObservedObject var model: AppModel
    var body: some View {
        NativeSettingsForm {
            Section("Modul") {
                Toggle("Systemlautstärke-Modul", isOn: audioBinding(\.isEnabled))
                Toggle("Mute-Taste anzeigen", isOn: audioBinding(\.showMute))
                Toggle("Audioausgabeauswahl anzeigen", isOn: audioBinding(\.showOutputPicker))
                Toggle("Änderungen als Notch-HUD", isOn: audioBinding(\.showHUD))
            }

            Section {
                LabeledContent("Aktuelle Systemlautstärke") {
                    HStack(spacing: 10) {
                        NooksiSymbol(
                            name: model.systemAudio.isMuted ? "speaker.slash.fill" : "speaker.fill",
                            role: .secondary,
                            compact: true
                        )
                        Slider(
                            value: Binding(
                                get: { model.systemVolume },
                                set: { model.setSystemVolume($0) }
                            ),
                            in: 0...1
                        )
                        .disabled(!model.systemAudio.canSetVolume)
                        NooksiSymbol(name: "speaker.wave.3.fill", role: .secondary, compact: true)
                    }
                }
                LabeledContent("Ausgabegerät") {
                    Label(model.systemAudio.deviceName, systemImage: model.systemAudio.transport.symbol)
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("Aktuelle Ausgabe")
            } footer: {
                if !model.systemAudio.canSetVolume {
                    Text("Dieses Ausgabegerät unterstützt keine softwareseitige Lautstärkeregelung.")
                }
            }
        }
    }
    private func audioBinding(_ keyPath: WritableKeyPath<AudioSettings, Bool>) -> Binding<Bool> {
        Binding(get: { model.settings.audio[keyPath: keyPath] }, set: { value in var copy = model.settings.audio; copy[keyPath: keyPath] = value; model.settings.audio = copy })
    }
}

private struct AboutSettingsView: View {
    @ObservedObject var model: AppModel
    @State private var confirmingReset = false
    var body: some View {
        NativeSettingsForm {
            Section {
                HStack(spacing: 16) {
                    NooksiAppIconView(size: 58)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("nooksi")
                            .font(NooksiTypography.font(.title2).weight(.semibold))
                        Text("Native macOS productivity overlay")
                            .font(NooksiTypography.font(.caption))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .padding(.vertical, 4)
            }

            Section("Version") {
                LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0")
                LabeledContent("Build", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1")
                LabeledContent("Bildschirmaufnahme", value: model.screenshotCaptureService.hasPermission() ? "Erlaubt" : "Nicht erlaubt")
                LabeledContent("Updates") {
                    HStack {
                        Text(model.updateController.configurationState == .ready ? "Signierter Update-Kanal" : "Im Entwicklungsbuild nicht konfiguriert")
                            .foregroundStyle(.secondary)
                        Button("Nach Updates suchen …") { model.updateController.checkForUpdates() }
                            .disabled(model.updateController.configurationState != .ready)
                    }
                }
            }

            Section("Datenschutz") {
                Label {
                    Text("Einstellungen, Dateien, Termine und Medien bleiben lokal. Nur für das Wetter wird dein ungefährer Standort an Open-Meteo übertragen. Keine Telemetrie.")
                        .font(NooksiTypography.font(.callout))
                } icon: {
                    Image(systemName: "lock.shield.fill")
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(Color.accentColor)
                }
            }

            Section("Diagnose") {
                Button("Diagnoseinformationen exportieren …") { model.exportDiagnostics() }
                Button("Einrichtungsassistent öffnen …") { model.requestOnboarding() }
            }

            Section {
                Button("Alle Einstellungen zurücksetzen", role: .destructive) {
                    confirmingReset = true
                }
            } footer: {
                Text("Dadurch werden alle persönlichen Einstellungen auf die Standardwerte zurückgesetzt.")
            }
        }
        .alert("Alle Einstellungen zurücksetzen?", isPresented: $confirmingReset) {
            Button("Abbrechen", role: .cancel) {}
            Button("Zurücksetzen", role: .destructive) { model.settings.resetAll() }
        }
    }
}

struct OnboardingView: View {
    @ObservedObject var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let onFinish: () -> Void
    @State private var step = 0
    @State private var screenRecordingAllowed = CGPreflightScreenCaptureAccess()
    @State private var loginEnabled = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                ForEach(0..<3, id: \.self) { index in
                    Capsule()
                        .fill(index <= step ? PremiumDesignTokens.interactive : Color.white.opacity(0.10))
                        .frame(width: index == step ? 30 : 10, height: 4)
                }
            }
            .animation(reduceMotion ? nil : NooksiMotion.content, value: step)
            .padding(.top, 24)

            Group {
                switch step {
                case 0: welcomeStep
                case 1: demoStep
                default: permissionsStep
                }
            }
            .id(step)
            .transition(.opacity.combined(with: .offset(y: 6)))
            .animation(reduceMotion ? nil : NooksiMotion.content, value: step)
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            HStack(spacing: 12) {
                Label("Deine Dateien und Termine bleiben auf deinem Mac.", systemImage: "lock.fill")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                Spacer()
                if step > 0 {
                    Button("Zurück") { step -= 1 }
                        .buttonStyle(PremiumPressButtonStyle())
                }
                Button(step == 2 ? "Loslegen" : "Weiter") { advance() }
                .buttonStyle(PrimaryButtonStyle())
                .keyboardShortcut(.defaultAction)
            }
            .padding(22)
            .background(PremiumDesignTokens.midnightBottom.opacity(0.72))
        }
        .frame(width: 560, height: 570)
        .background(
            LinearGradient(
                colors: [PremiumDesignTokens.midnightTop, PremiumDesignTokens.midnightBottom],
                startPoint: .top,
                endPoint: .bottom
            )
        )
    }

    private var welcomeStep: some View {
        VStack(spacing: 18) {
            NooksiAppIconView(size: 94)
                .shadow(color: .black.opacity(0.45), radius: 22, y: 12)
            VStack(spacing: 7) {
                Text("Willkommen bei nooksi")
                    .font(NooksiTypography.font(size: 28, weight: .bold))
                Text("Dein privates Command Center direkt an der Notch")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                onboardingFeature("play.fill", "Medien")
                onboardingFeature("tray.full.fill", "Ablage")
                onboardingFeature("calendar", "Agenda")
            }
            Text("Musik steuern, Dinge kurz ablegen und den nächsten Termin im Blick behalten – ohne den aktuellen Kontext zu verlassen.")
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 410)
                .lineSpacing(2)
        }
        .padding(.horizontal, 34)
    }

    private var demoStep: some View {
        VStack(spacing: 18) {
            VStack(spacing: 5) {
                Text("Ein Griff nach oben. Alles da.")
                    .font(NooksiTypography.font(size: 24, weight: .bold))
                Text("Probiere die Vorschau aus – noch ohne Berechtigungen.")
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
            }
            OnboardingNotchDemo()
            HStack(spacing: 18) {
                demoCallout("1", "Zur Notch bewegen")
                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                demoCallout("2", "Kontext sehen")
                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                demoCallout("3", "Direkt handeln")
            }
        }
        .padding(.horizontal, 30)
    }

    private var permissionsStep: some View {
        ScrollView {
            VStack(spacing: 14) {
                VStack(spacing: 5) {
                    Text("Nur verbinden, was du brauchst")
                        .font(NooksiTypography.font(size: 23, weight: .bold))
                    Text("Jede Freigabe aktiviert genau einen klaren Nutzen.")
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                }
                .padding(.bottom, 4)

                permissionRow(
                    title: "Screenshots direkt ablegen",
                    subtitle: "Benötigt Bildschirmaufnahme",
                    symbol: "camera.viewfinder",
                    granted: screenRecordingAllowed
                ) {
                    _ = CGRequestScreenCaptureAccess()
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(500))
                        screenRecordingAllowed = CGPreflightScreenCaptureAccess()
                    }
                }

                permissionRow(
                    title: "Nächsten Termin sehen",
                    subtitle: "Kalender bleibt ausschließlich lesbar",
                    symbol: "calendar",
                    granted: model.calendar.access == .available
                ) { Task { await model.calendar.requestAccess() } }

                permissionRow(
                    title: "Wetter am aktuellen Ort",
                    subtitle: "Überträgt nur den ungefähren Standort an Open-Meteo",
                    symbol: "cloud.sun.fill",
                    granted: WeatherService.isAuthorized(model.weather.authorization)
                ) { model.weather.requestAccess() }

                permissionRow(
                    title: "Medien aus Apps und Browsern steuern",
                    subtitle: "macOS fragt erst beim ersten echten Zugriff",
                    symbol: "play.circle.fill",
                    granted: nil,
                    action: nil
                )

                permissionRow(
                    title: "Nach dem Login bereit sein",
                    subtitle: "Kann jederzeit deaktiviert werden",
                    symbol: "power",
                    granted: loginEnabled,
                    canDisable: true
                ) { setLogin(!loginEnabled) }

                HStack(spacing: 12) {
                    Image(systemName: "clipboard")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(PremiumDesignTokens.interactive)
                        .frame(width: 34, height: 34)
                        .background(PremiumDesignTokens.selectedSurface, in: RoundedRectangle(cornerRadius: 9))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Privater Clipboard-Verlauf").font(.system(size: 12.5, weight: .semibold))
                        Text("Opt-in · lokal · maximal 25 Einträge").font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Toggle("", isOn: Binding(
                        get: { model.settings.clipboardHistoryEnabled },
                        set: { model.settings.clipboardHistoryEnabled = $0 }
                    )).labelsHidden()
                }
                .padding(11)
                .background(PremiumDesignTokens.surface1, in: RoundedRectangle(cornerRadius: 13, style: .continuous))

                if let loginError {
                    Text(loginError).font(.system(size: 11)).foregroundStyle(.red)
                }
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 18)
        }
        .scrollIndicators(.hidden)
    }

    private func onboardingFeature(_ symbol: String, _ title: LocalizedStringKey) -> some View {
        Label(title, systemImage: symbol)
            .font(.system(size: 11.5, weight: .semibold))
            .padding(.horizontal, 11)
            .frame(height: 30)
            .background(PremiumDesignTokens.surface2, in: Capsule())
            .overlay { Capsule().stroke(PremiumDesignTokens.hairline, lineWidth: 0.5) }
    }

    private func demoCallout(_ number: String, _ title: LocalizedStringKey) -> some View {
        VStack(spacing: 5) {
            Text(number)
                .font(NooksiTypography.font(size: 10, weight: .bold))
                .foregroundStyle(PremiumDesignTokens.interactive)
            Text(title)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.secondary)
        }
    }

    private func advance() {
        if step < 2 { step += 1 }
        else {
            model.settings.hasCompletedOnboarding = true
            onFinish()
        }
    }

    private func permissionRow(
        title: LocalizedStringKey,
        subtitle: LocalizedStringKey,
        symbol: String,
        granted: Bool?,
        canDisable: Bool = false,
        action: (() -> Void)?
    ) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .semibold))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(granted == false ? Color.orange : PremiumDesignTokens.interactive)
                .frame(width: 34, height: 34)
                .background((granted == false ? Color.orange : PremiumDesignTokens.interactive).opacity(0.12), in: RoundedRectangle(cornerRadius: 9))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 12.5, weight: .semibold))
                Text(subtitle).font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Spacer()
            if let action {
                Button(granted == true ? "Aktiv" : "Einrichten", action: action)
                    .buttonStyle(PremiumPressButtonStyle())
                    .disabled(granted == true && !canDisable)
            } else {
                Text("Automatisch")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(11)
        .background(PremiumDesignTokens.surface1, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 13, style: .continuous).stroke(PremiumDesignTokens.hairline, lineWidth: 0.5) }
    }

    private func setLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
            loginEnabled = enabled
            loginError = nil
        } catch {
            loginEnabled = SMAppService.mainApp.status == .enabled
            loginError = error.localizedDescription
        }
    }
}

private struct OnboardingNotchDemo: View {
    @State private var selection = 0

    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(Color.black)
                if selection == 0 {
                    LinearGradient(
                        colors: [
                            Color.black,
                            Color(red: 0.08, green: 0.16, blue: 0.23),
                            Color(red: 0.20, green: 0.27, blue: 0.31)
                        ],
                        startPoint: .top,
                        endPoint: .bottomTrailing
                    )
                    .transition(.opacity)
                    LinearGradient(
                        stops: [
                            .init(color: .black, location: 0),
                            .init(color: .black, location: 0.38),
                            .init(color: .black.opacity(0.28), location: 0.62),
                            .init(color: .clear, location: 1)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
                VStack(spacing: 12) {
                    HStack(spacing: 10) {
                        ForEach(0..<3) { index in
                            Button { selection = index } label: {
                                NooksiSymbol(
                                    name: ["play.fill", "tray.full.fill", "calendar"][index],
                                    role: .navigation,
                                    isActive: selection == index
                                )
                                    .frame(width: 28, height: 28)
                                    .background(selection == index ? PremiumDesignTokens.selectedSurface : .clear, in: RoundedRectangle(cornerRadius: 8))
                            }
                            .buttonStyle(PremiumPressButtonStyle())
                        }
                    }

                    Group {
                        switch selection {
                        case 0:
                            VStack(spacing: 7) {
                                HStack(spacing: 12) {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text("Night Drive").font(.system(size: 15, weight: .semibold))
                                        Text("Browser · spielt gerade").font(.system(size: 11)).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    NooksiSymbol(name: "backward.end.fill", role: .secondary, compact: true)
                                        .nooksiIconSurface(role: .secondary, compact: true)
                                    NooksiSymbol(name: "pause.fill", role: .primary, compact: true)
                                        .nooksiIconSurface(role: .primary, compact: true)
                                    NooksiSymbol(name: "forward.end.fill", role: .secondary, compact: true)
                                        .nooksiIconSurface(role: .secondary, compact: true)
                                }
                                VStack(alignment: .leading, spacing: 5) {
                                    NooksiProgress(
                                        value: 0.62,
                                        tint: Color(red: 0.52, green: 0.66, blue: 0.72)
                                    )
                                }
                            }
                            .padding(.horizontal, 11)
                            .padding(.vertical, 9)
                            .nooksiSurface(cornerRadius: 13)
                        case 1:
                            Label("Datei hier ablegen – Original bleibt unverändert", systemImage: "arrow.down.doc.fill")
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(.secondary)
                        default:
                            HStack {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("Design Review").font(.system(size: 15, weight: .semibold))
                                    Text("In 10 Minuten · Studio").font(.system(size: 11)).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text("Beitreten")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(PremiumDesignTokens.interactiveForeground)
                                    .padding(.horizontal, 10).frame(height: 28)
                                    .background(PremiumDesignTokens.interactive, in: RoundedRectangle(cornerRadius: 8))
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 62)
                    .contentTransition(.opacity)
                    .animation(NooksiMotion.content, value: selection)
                }
                .padding(.horizontal, 20)
                .padding(.top, 13)
                .padding(.bottom, 18)
            }
            .frame(width: 440, height: 132)
            .clipShape(NotchShape(radius: 24, shoulderWidth: 14, shoulderDepth: 14, style: .notch))
            .overlay { NotchShape(radius: 24, shoulderWidth: 14, shoulderDepth: 14, style: .notch).stroke(PremiumDesignTokens.hairline, lineWidth: 0.6) }
            .shadow(color: .black.opacity(0.38), radius: 24, y: 12)
        }
    }
}
