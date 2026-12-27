import SwiftUI

/// The building blocks of the settings, in the same black, white and rounded
/// language as the island.
struct SettingsCard<Content: View>: View {
    var title: LocalizedStringKey?
    var footer: LocalizedStringKey?
    @ViewBuilder let content: Content

    init(_ title: LocalizedStringKey? = nil, footer: LocalizedStringKey? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.footer = footer
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title {
                Text(title)
                    .font(NooksiTypography.font(size: 13, weight: .semibold))
                    .foregroundStyle(PremiumDesignTokens.secondary)
                    .padding(.leading, 14)
                    .accessibilityAddTraits(.isHeader)
            }
            VStack(spacing: 0) {
                Group(subviews: content) { rows in
                    ForEach(rows) { row in
                        if row.id != rows.first?.id {
                            Rectangle().fill(PremiumDesignTokens.hairline).frame(height: 1).padding(.leading, 14)
                        }
                        row
                    }
                }
            }
            .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            if let footer {
                Text(footer)
                    .font(NooksiTypography.content(size: 12))
                    .foregroundStyle(PremiumDesignTokens.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 14)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct SettingsRow<Accessory: View>: View {
    @Environment(\.isEnabled) private var isEnabled
    let title: Text
    var detail: LocalizedStringKey?
    @ViewBuilder let accessory: Accessory

    init(_ title: LocalizedStringKey, detail: LocalizedStringKey? = nil, @ViewBuilder accessory: () -> Accessory) {
        self.init(text: Text(title), detail: detail, accessory: accessory)
    }

    init(text: Text, detail: LocalizedStringKey? = nil, @ViewBuilder accessory: () -> Accessory) {
        title = text
        self.detail = detail
        self.accessory = accessory()
    }

    var body: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                title.font(NooksiTypography.font(size: 13, weight: .medium))
                if let detail {
                    Text(detail)
                        .font(NooksiTypography.content(size: 12))
                        .foregroundStyle(PremiumDesignTokens.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .opacity(isEnabled ? 1 : 0.45)
            Spacer(minLength: 0)
            accessory
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .frame(minHeight: 46)
    }
}

extension SettingsRow where Accessory == SettingsValue {
    init(_ title: LocalizedStringKey, value: String) { self.init(title) { SettingsValue(value) } }
}

struct SettingsValue: View {
    let value: String
    init(_ value: String) { self.value = value }

    var body: some View {
        Text(value)
            .font(NooksiTypography.content(size: 13).monospacedDigit())
            .foregroundStyle(PremiumDesignTokens.secondary)
            .lineLimit(1)
            .truncationMode(.middle)
    }
}

struct SettingsToggle: View {
    let title: Text
    var detail: LocalizedStringKey?
    @Binding var isOn: Bool

    init(_ title: LocalizedStringKey, detail: LocalizedStringKey? = nil, isOn: Binding<Bool>) {
        self.init(text: Text(title), detail: detail, isOn: isOn)
    }

    init(text: Text, detail: LocalizedStringKey? = nil, isOn: Binding<Bool>) {
        title = text
        self.detail = detail
        _isOn = isOn
    }

    var body: some View {
        SettingsRow(text: title, detail: detail) {
            Toggle(isOn: $isOn) { title }.toggleStyle(NooksiSwitchStyle())
        }
    }
}

/// White when on, like the play button; the label stands in the row.
struct NooksiSwitchStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View { Switch(configuration: configuration) }

    private struct Switch: View {
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @Environment(\.colorSchemeContrast) private var contrast
        let configuration: ToggleStyleConfiguration

        var body: some View {
            let isOn = configuration.isOn
            Button { configuration.isOn.toggle() } label: {
                Capsule()
                    .fill(Color.white.opacity(isOn ? 0.94 : (contrast == .increased ? 0.34 : 0.17)))
                    .frame(width: 38, height: 22)
                    .overlay(alignment: isOn ? .trailing : .leading) {
                        Circle().fill(isOn ? Color.black : Color.white).frame(width: 16, height: 16).padding(3)
                    }
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .opacity(isEnabled ? 1 : 0.4)
            .animation(reduceMotion ? nil : .spring(response: 0.26, dampingFraction: 0.8), value: isOn)
            .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label } }
        }
    }
}

struct SettingsSlider: View {
    let title: LocalizedStringKey
    let label: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let format: (Double) -> String

    init(_ title: String.LocalizationValue, value: Binding<Double>, in range: ClosedRange<Double>, format: @escaping (Double) -> String = { "\(Int($0.rounded()))" }) {
        label = String(localized: title)
        self.title = LocalizedStringKey(label)
        _value = value
        self.range = range
        self.format = format
    }

    var body: some View {
        SettingsRow(title) {
            HStack(spacing: 12) {
                NooksiSlider(value: (value - range.lowerBound) / (range.upperBound - range.lowerBound), label: label) { fraction, _ in
                    value = range.lowerBound + fraction * (range.upperBound - range.lowerBound)
                }
                .frame(width: 190)
                SettingsValue(format(value)).frame(width: 46, alignment: .trailing)
            }
        }
    }
}

/// A pill that shows the current choice and opens a system menu.
struct SettingsMenu<Value: Hashable>: View {
    let title: LocalizedStringKey
    @Binding var selection: Value
    let options: [(value: Value, name: String)]

    init(_ title: LocalizedStringKey, selection: Binding<Value>, options: [(value: Value, name: String)]) {
        self.title = title
        _selection = selection
        self.options = options
    }

    var body: some View {
        SettingsRow(title) {
            SettingsMenuButton(title: title, selection: $selection, options: options)
        }
    }
}

struct SettingsMenuButton<Value: Hashable>: View {
    @Environment(\.isEnabled) private var isEnabled
    let title: LocalizedStringKey
    @Binding var selection: Value
    let options: [(value: Value, name: String)]
    @State private var hovering = false

    var body: some View {
        Menu {
            Picker(title, selection: $selection) {
                ForEach(options, id: \.value) { Text($0.name).tag($0.value) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            HStack(spacing: 6) {
                Text(options.first { $0.value == selection }?.name ?? "")
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .bold)).opacity(0.55)
            }
            .font(NooksiTypography.font(size: 12, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 11)
            .frame(height: 26)
            .background(Color.white.opacity(hovering && isEnabled ? 0.18 : 0.11), in: Capsule())
            .contentShape(Capsule())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .opacity(isEnabled ? 1 : 0.4)
        .onHover { hovering = $0 }
        .accessibilityLabel(title)
        .accessibilityValue(options.first { $0.value == selection }?.name ?? "")
    }
}

struct SettingsWarning: View {
    let text: Text
    init(_ text: LocalizedStringKey) { self.text = Text(text) }
    init(verbatim text: String) { self.text = Text(verbatim: text) }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            text.fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .font(NooksiTypography.font(size: 12, weight: .medium))
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }
}

/// The top of a display with the island as it is set right now.
struct IslandPreview: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var settings: AppSettingsStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let artwork: ResolvedArtwork
    @State private var isOpen = false

    private static let openScale: CGFloat = 0.62

    init(model: AppModel, artwork: ResolvedArtwork) {
        self.model = model
        self.artwork = artwork
        _settings = ObservedObject(wrappedValue: model.settings)
    }

    var body: some View {
        let display = settings.displaySettings
        let hasHousing = model.currentDisplayHasPhysicalNotch
        ZStack(alignment: .top) {
            LinearGradient(
                colors: [Color(red: 0.36, green: 0.47, blue: 0.66), Color(red: 0.72, green: 0.56, blue: 0.58)],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
            Rectangle().fill(.black.opacity(0.16)).frame(height: barHeight)
            island(display, hasHousing: hasHousing)
        }
        .frame(height: 178)
        .overlay(alignment: .bottom) {
            NooksiSegments(values: [false, true], selection: $isOpen) { $0 ? String(localized: "Geöffnet") : String(localized: "Geschlossen") }
                .frame(width: 210)
                .background(.black.opacity(0.55), in: Capsule())
                .padding(.bottom, 10)
        }
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .environment(\.colorScheme, .dark)
    }

    private var barHeight: CGFloat { max(model.currentNotchSize.height, 24) }

    private func geometry(hasHousing: Bool) -> NotchGeometry {
        .resolve(
            state: isOpen ? .expanded(.media) : .idle, hasPhysicalNotch: hasHousing, notchSize: model.currentNotchSize,
            settings: settings.displaySettings, accessories: hasHousing ? settings.displaySettings.notchAccessories : .empty
        )
    }

    private func island(_ display: DisplaySettings, hasHousing: Bool) -> some View {
        let geometry = geometry(hasHousing: hasHousing)
        let scale = isOpen ? Self.openScale : 1
        let shape = NotchShape(
            radius: geometry.cornerRadius * scale,
            shoulderWidth: (geometry.shoulder ?? display.shoulderWidth) * scale,
            shoulderDepth: (geometry.shoulder ?? display.shoulderDepth) * scale,
            style: hasHousing ? .notch : display.artificialShape
        )
        let isHidden = !isOpen && !hasHousing && !display.artificialNotchVisible
        return ZStack {
            shape.fill(.black.opacity(isHidden ? 0.12 : 1))
            if isHidden { shape.stroke(.white.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [4, 3])) }
            else if isOpen { openContent.transition(.opacity) }
            else if hasHousing { housingContent(display.notchAccessories).transition(.opacity) }
            else { closedContent.padding(.horizontal, display.shoulderWidth + 9).transition(.opacity) }
        }
        .frame(width: geometry.size.width * scale, height: geometry.size.height * scale)
        .clipShape(shape)
        .offset(x: geometry.centerOffset)
        .animation(reduceMotion ? nil : NooksiMotion.island(speed: display.animationSpeed, springIntensity: display.springIntensity), value: geometry)
        .animation(reduceMotion ? nil : NooksiMotion.content, value: display)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Vorschau der Notch")
    }

    private var closedContent: some View {
        HStack(spacing: 8) {
            CoverView(artwork: artwork, cornerRadius: 4.5).frame(width: 20, height: 20)
            Text("Titel").font(NooksiTypography.font(size: 12, weight: .semibold))
            Spacer(minLength: 0)
            EqualizerBars(color: artwork.palette.color, isPlaying: false).frame(width: 20, height: 14)
        }
    }

    private func housingContent(_ sides: NotchAccessories) -> some View {
        HStack(spacing: 0) {
            symbol(sides.leading).frame(width: sides.leading.width)
            // The housing itself, a touch lighter so it can be told apart.
            UnevenRoundedRectangle(bottomLeadingRadius: 9, bottomTrailingRadius: 9, style: .continuous)
                .fill(Color(white: 0.11))
                .frame(width: model.currentNotchSize.width)
            symbol(sides.trailing).frame(width: sides.trailing.width)
        }
    }

    @ViewBuilder private func symbol(_ accessory: NotchAccessory) -> some View {
        switch accessory {
        case .none: Color.clear
        case .waveform: Image(systemName: "waveform").font(.system(size: 14, weight: .bold)).foregroundStyle(artwork.palette.color)
        case .cover: CoverView(artwork: artwork, cornerRadius: 5).frame(width: 20, height: 20)
        case .playPause: Image(systemName: "pause.fill").font(.system(size: 13, weight: .bold)).foregroundStyle(artwork.palette.color)
        case .next: Image(systemName: "forward.end.fill").font(.system(size: 13, weight: .bold)).foregroundStyle(artwork.palette.color)
        case .agenda:
            HStack(spacing: 5) {
                Circle().fill(.orange).frame(width: 6, height: 6)
                Text(verbatim: "12 min").font(NooksiTypography.font(size: 12, weight: .semibold).monospacedDigit())
            }
        case .weather:
            HStack(spacing: 5) {
                Image(systemName: "cloud.sun.fill").symbolRenderingMode(.multicolor)
                Text(verbatim: "18°")
            }
            .font(NooksiTypography.font(size: 12, weight: .semibold))
        case .timer:
            HStack(spacing: 4) {
                Image(systemName: "timer").font(.system(size: 11, weight: .semibold))
                Text(verbatim: "12:00").font(NooksiTypography.font(size: 12, weight: .semibold).monospacedDigit())
            }
        }
    }

    private var openContent: some View {
        HStack(alignment: .center, spacing: 14) {
            CoverView(artwork: artwork, cornerRadius: 9).frame(width: 58, height: 58)
            VStack(alignment: .leading, spacing: 7) {
                Capsule().fill(.white.opacity(0.85)).frame(width: 96, height: 7)
                Capsule().fill(.white.opacity(0.4)).frame(width: 62, height: 6)
                Capsule().fill(.white.opacity(0.2)).frame(height: 4).overlay(alignment: .leading) { Capsule().fill(.white.opacity(0.85)).frame(width: 60) }.padding(.top, 6)
            }
            RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.white.opacity(0.08)).frame(width: 96, height: 72)
        }
        .padding(.horizontal, 26)
        .padding(.top, 14)
    }
}
