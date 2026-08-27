import AppKit
import ServiceManagement
import SwiftUI

private enum SettingsSection: String, CaseIterable, Identifiable {
    case general = "Allgemein"
    case behavior = "Verhalten"
    case appearance = "Erscheinungsbild"
    case modules = "Module"
    case screenshots = "Screenshots"
    case audio = "Audio"
    case about = "Über Notch Box"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .general: "gear"
        case .behavior: "cursorarrow.motionlines"
        case .appearance: "paintbrush"
        case .modules: "square.grid.2x2"
        case .screenshots: "camera.viewfinder"
        case .audio: "speaker.wave.2"
        case .about: "info.circle"
        }
    }

    var color: Color {
        switch self {
        case .general: Color(nsColor: .systemGray)
        case .behavior: Color(nsColor: .systemBlue)
        case .appearance: Color(nsColor: .systemPurple)
        case .modules: Color(nsColor: .systemOrange)
        case .screenshots: Color(nsColor: .systemTeal)
        case .audio: Color(nsColor: .systemPink)
        case .about: Color.accentColor
        }
    }
}

struct SettingsView: View {
    @ObservedObject private var model: AppModel
    @State private var selection = SettingsSection.general

    init(model: AppModel) { _model = ObservedObject(wrappedValue: model) }

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                Section {
                    ForEach(SettingsSection.allCases) { section in
                        HStack(spacing: 10) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(section.color.gradient)
                                Image(systemName: section.icon)
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(.white)
                            }
                            .frame(width: 26, height: 26)
                            .shadow(color: section.color.opacity(0.2), radius: 2, y: 1)

                            Text(LocalizedStringKey(section.rawValue))
                                .lineLimit(1)
                        }
                        .padding(.vertical, 2)
                        .tag(section)
                    }
                }
            }
            .listStyle(.sidebar)
            .navigationTitle("Notch Box")
            .navigationSplitViewColumnWidth(min: 190, ideal: 210, max: 240)
        } detail: {
            Group {
                switch selection {
                case .general: GeneralSettingsView(settings: model.settings)
                case .behavior: BehaviorSettingsView(settings: model.settings)
                case .appearance: AppearanceSettingsView(settings: model.settings)
                case .modules: ModuleSettingsView(settings: model.settings)
                case .screenshots: ScreenshotSettingsView(model: model)
                case .audio: AudioSettingsView(model: model)
                case .about: AboutSettingsView(model: model)
                }
            }
            .navigationTitle(Text(LocalizedStringKey(selection.rawValue)))
            .background(Color(nsColor: .windowBackgroundColor))
        }
        .navigationSplitViewStyle(.balanced)
        .tint(Color(nsColor: .controlAccentColor))
        .frame(minWidth: 780, minHeight: 580)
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
            .contentMargins(.horizontal, 22, for: .scrollContent)
            .contentMargins(.vertical, 16, for: .scrollContent)
    }
}

private struct GeneralSettingsView: View {
    @ObservedObject var settings: AppSettingsStore
    @State private var loginEnabled = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        NativeSettingsForm {
            Section("App") {
                Toggle("Beim Anmelden starten", isOn: loginBinding)
                if let loginError {
                    Label(loginError, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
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
                    Text("Screenshot").tag(NotchModule.screenshots)
                    Text("Uhr").tag(NotchModule.clock)
                }
                .pickerStyle(.menu)
                Picker("Globaler Shortcut", selection: $settings.shortcutKeyCode) {
                    Text("⌥⌘N").tag(UInt32(45))
                    Text("⌥⌘B").tag(UInt32(11))
                    Text("⌥⌘Leertaste").tag(UInt32(49))
                }
                .pickerStyle(.menu)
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
                Toggle("Beim Hover zunächst kompakt öffnen", isOn: $settings.useCompactOnHover)
                    .disabled(!settings.hoverEnabled)
                    .help("Ausgeschaltet öffnet die Notch beim Hover direkt die vollständige Ansicht.")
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
                        style: .notch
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

            Section("Größe") {
                appearanceSlider("Ruhehöhe", \.idleHeight, 0...44)
                appearanceSlider("Hover-Breite", \.compactWidth, 340...560)
                appearanceSlider("Hover-Höhe", \.compactHeight, 128...180)
                appearanceSlider("Geöffnete Breite", \.expandedWidth, 520...1000)
                appearanceSlider("Geöffnete Höhe", \.expandedHeight, 190...420)
                appearanceSlider("Hover-Skalierung", \.compactScale, 0.75...1.35)
                appearanceSlider("Geöffnete Skalierung", \.expandedScale, 0.75...1.35)
            }

            Section("Form & Material") {
                Picker("Form ohne physische Notch", selection: shapeBinding) {
                    Text("Notch").tag(ArtificialShape.notch)
                    Text("Insel").tag(ArtificialShape.island)
                    Text("Pill").tag(ArtificialShape.pill)
                }
                .pickerStyle(.segmented)
                appearanceSlider("Schulterbreite", \.shoulderWidth, 8...42)
                appearanceSlider("Schultertiefe", \.shoulderDepth, 4...28)
                appearanceSlider("Eckenradius", \.cornerRadius, 14...38)
                appearanceSlider("Deckkraft", \.opacity, 0.72...1)
                appearanceSlider("Schatten", \.shadowStrength, 0...0.7)
                appearanceSlider("Material", \.materialStrength, 0...0.35)
                appearanceSlider("Farbverlauf", \.gradientStrength, 0...0.18)
                appearanceSlider("Cover-Glow", \.coverGlow, 0...0.6)
            }

            Section("Animation") {
                appearanceSlider("Animationsgeschwindigkeit", \.animationSpeed, 0.6...1.8)
                appearanceSlider("Federbewegung", \.springIntensity, 0...0.22)
            }

            Section("Voreinstellungen") {
                LabeledContent("Größenprofil") {
                    ControlGroup {
                        Button("Eng") { applyPreset(.compact) }
                        Button("Ausgewogen") { applyPreset(.normal) }
                        Button("Weit") { applyPreset(.spacious) }
                    }
                }
                Button("Erscheinungsbild zurücksetzen") { settings.resetAppearance() }
            }
        }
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
                Text(settings.displaySettings[keyPath: keyPath], format: .number.precision(.fractionLength(2)))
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
            copy.compactWidth = 380; copy.compactHeight = 128; copy.expandedWidth = 600; copy.expandedHeight = 214
        case .normal:
            copy.compactWidth = 420; copy.compactHeight = 132; copy.expandedWidth = 680; copy.expandedHeight = 238
        case .spacious:
            copy.compactWidth = 470; copy.compactHeight = 146; copy.expandedWidth = 820; copy.expandedHeight = 280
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

                        Menu {
                            ForEach(LiveActivityBehavior.allCases) { behavior in
                                Button {
                                    settings.updateModule(module.id) { $0.liveActivityBehavior = behavior }
                                } label: {
                                    if module.liveActivityBehavior == behavior {
                                        Label(activityName(behavior), systemImage: "checkmark")
                                    } else {
                                        Text(activityName(behavior))
                                    }
                                }
                            }
                        } label: {
                            Image(systemName: "waveform.path.ecg")
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                        .help("Verhalten bei Live Activity")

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

            Section("Uhrzeit & Datum") {
                Picker("Anzeige", selection: clockBinding(\.placement)) {
                    Text("Ruhezustand").tag(ClockPlacement.idle)
                    Text("Beim Hover").tag(ClockPlacement.compact)
                    Text("Geöffnet").tag(ClockPlacement.expanded)
                    Text("Überall").tag(ClockPlacement.everywhere)
                }
                .pickerStyle(.menu)
                Toggle("24-Stunden-Format", isOn: clockBinding(\.use24HourTime))
                Toggle("Sekunden anzeigen", isOn: clockBinding(\.showSeconds))
                Toggle("Datum anzeigen", isOn: clockBinding(\.showDate))
                Toggle("Ausführliches Datum", isOn: clockBinding(\.detailedDate))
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
    private func clockBinding<Value>(_ keyPath: WritableKeyPath<ClockSettings, Value>) -> Binding<Value> {
        Binding(get: { settings.clock[keyPath: keyPath] }, set: { value in
            var copy = settings.clock; copy[keyPath: keyPath] = value; settings.clock = copy
        })
    }
    private func moduleName(_ id: FeatureModuleID) -> String {
        switch id { case .media: "Medien"; case .files: "Dateien"; case .screenshots: "Screenshots"; case .clock: "Uhrzeit & Datum"; case .systemVolume: "Systemlautstärke"; case .systemHUD: "Systemstatus / HUD" }
    }
    private func moduleIcon(_ id: FeatureModuleID) -> String {
        switch id { case .media: "play.fill"; case .files: "tray.full"; case .screenshots: "camera"; case .clock: "clock"; case .systemVolume: "speaker.wave.2"; case .systemHUD: "waveform.path.ecg" }
    }
    private func positionName(_ position: ModulePosition) -> String {
        switch position { case .leading: "Links"; case .center: "Mitte"; case .trailing: "Rechts" }
    }
    private func activityName(_ behavior: LiveActivityBehavior) -> String {
        switch behavior { case .replace: "Live Activity ersetzt Modul"; case .coexist: "Nebeneinander"; case .hide: "Modul ausblenden" }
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
                        .font(.caption)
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
                        Image(systemName: model.systemAudio.isMuted ? "speaker.slash.fill" : "speaker.fill")
                            .symbolRenderingMode(.hierarchical)
                            .foregroundStyle(.secondary)
                        Slider(
                            value: Binding(
                                get: { model.systemVolume },
                                set: { model.setSystemVolume($0) }
                            ),
                            in: 0...1
                        )
                        .disabled(!model.systemAudio.canSetVolume)
                        Image(systemName: "speaker.wave.3.fill")
                            .symbolRenderingMode(.hierarchical)
                            .foregroundStyle(.secondary)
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
                    ZStack {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(Color(nsColor: .controlAccentColor).gradient)
                        Image(systemName: "rectangle.topthird.inset.filled")
                            .font(.system(size: 27, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                    .frame(width: 58, height: 58)
                    .shadow(color: Color(nsColor: .controlAccentColor).opacity(0.2), radius: 4, y: 2)
                    .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Notch Box")
                            .font(.title2.weight(.semibold))
                        Text("Native macOS productivity overlay")
                            .font(.caption)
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
            }

            Section("Datenschutz") {
                Label {
                    Text("Alle Einstellungen und Metadaten bleiben lokal. Notch Box sendet keine Telemetrie.")
                        .font(.callout)
                } icon: {
                    Image(systemName: "lock.shield.fill")
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(Color.accentColor)
                }
            }

            Section("Diagnose") {
                Button("Diagnoseinformationen exportieren …") { model.exportDiagnostics() }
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
