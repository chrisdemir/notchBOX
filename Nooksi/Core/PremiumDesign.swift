import AppKit
import SwiftUI

enum AppearancePreset: String, Codable, CaseIterable, Identifiable, Sendable {
    case signature
    var id: String { rawValue }
    var title: String { "Nooksi" }
    var subtitle: String { "Monochrom. Ruhig. Immersiv." }
    var symbol: String { "circle.lefthalf.filled" }
}

enum PremiumDesignTokens {
    enum Spacing {
        static let xSmall: CGFloat = 4
        static let small: CGFloat = 8
        static let medium: CGFloat = 12
        static let large: CGFloat = 16
        static let xLarge: CGFloat = 24
        static let xxLarge: CGFloat = 32
    }

    static let compactRadius: CGFloat = 12
    static let controlRadius: CGFloat = 10
    static let cardRadius: CGFloat = 18
    static let glassRadius: CGFloat = 16
    static let hairlineOpacity = 0.08
    static let secondaryTextOpacity = 0.72
    static let tertiaryTextOpacity = 0.50
    static let hoverOpacity = 0.075
    static let pressedOpacity = 0.12
    static let midnightTop = Color.black
    static let midnightBottom = Color(red: 4/255, green: 4/255, blue: 5/255)
    static let pureBlack = Color.black
    static let surface1 = Color.white.opacity(0.045)
    static let surface2 = Color.white.opacity(0.075)
    static let selectedSurface = Color.white.opacity(0.12)
    static let glassSurface = Color.black.opacity(0.42)
    static let hairline = Color.white.opacity(hairlineOpacity)
    static let raised = surface2
    static let text = Color.white.opacity(0.96)
    static let secondary = text.opacity(0.72)
    static let tertiary = text.opacity(0.50)
    static let interactive = Color.white.opacity(0.94)
    static let interactiveForeground = Color.black.opacity(0.88)
}

enum NooksiControlRole: Sendable {
    case primary
    case secondary
    case navigation
    case tertiary
}

enum NooksiControlTokens {
    static let activeSymbolOpacity = 1.0
    static let inactiveNavigationOpacity = 0.82
    static let disabledSymbolOpacity = 0.34
    static let controlSpacing: CGFloat = 8
    static let compactControlSpacing: CGFloat = 6
    static let pressedScale: CGFloat = 0.955
    static let hoverScale: CGFloat = 1.025

    static func symbolSize(for role: NooksiControlRole, compact: Bool = false) -> CGFloat {
        switch role {
        case .primary: compact ? 12 : 15
        case .secondary: compact ? 10 : 11.5
        case .navigation: 12
        case .tertiary: compact ? 10 : 11
        }
    }

    static func symbolWeight(for role: NooksiControlRole) -> Font.Weight {
        switch role {
        case .primary, .navigation: .semibold
        case .secondary, .tertiary: .medium
        }
    }

    static func diameter(for role: NooksiControlRole, compact: Bool = false) -> CGFloat {
        switch role {
        case .primary: compact ? 30 : 38
        case .secondary: compact ? 26 : 30
        case .navigation: 28
        case .tertiary: compact ? 24 : 27
        }
    }

    static func symbolOpacity(
        for role: NooksiControlRole,
        isActive: Bool,
        isEnabled: Bool
    ) -> Double {
        guard isEnabled else { return disabledSymbolOpacity }
        if role == .navigation, !isActive { return inactiveNavigationOpacity }
        return activeSymbolOpacity
    }

    static func surfaceGlass(contrast: ColorSchemeContrast, strength: Double = 0.08) -> Glass {
        let baseOpacity = contrast == .increased ? 0.22 : 0.08
        let preferenceOpacity = min(max(strength, 0), 0.35) * 0.28
        return .regular.tint(.black.opacity(baseOpacity + preferenceOpacity))
    }

    static func controlGlass(for role: NooksiControlRole, contrast: ColorSchemeContrast) -> Glass {
        let opacity: Double
        switch role {
        case .primary: opacity = contrast == .increased ? 0.30 : 0.19
        case .secondary: opacity = contrast == .increased ? 0.20 : 0.08
        case .navigation: opacity = contrast == .increased ? 0.22 : 0.10
        case .tertiary: opacity = contrast == .increased ? 0.18 : 0.065
        }
        return .regular.tint(Color.primary.opacity(opacity)).interactive()
    }
}

enum NooksiMotion {
    static let press = Animation.easeOut(duration: 0.11)
    static let content = Animation.easeInOut(duration: 0.22)
    static let crossfade = Animation.easeInOut(duration: 0.22)
    static let container = Animation.spring(response: 0.34, dampingFraction: 0.88)

    static func container(speed: Double, springIntensity: Double = 0.08) -> Animation {
        let response = 0.34 / max(0.6, speed)
        let damping = max(0.80, min(0.94, 0.92 - springIntensity * 0.45))
        return .spring(response: response, dampingFraction: damping)
    }
}

enum NooksiTypography {
    static func font(size: CGFloat, weight: Font.Weight = .medium, design: Font.Design = .default) -> Font {
        .system(size: max(7, size), weight: weight, design: design)
    }

    static func font(_ style: Font.TextStyle) -> Font {
        switch style {
        case .largeTitle: font(size: 32, weight: .bold)
        case .title: font(size: 26, weight: .bold)
        case .title2: font(size: 22, weight: .bold)
        case .title3: font(size: 20, weight: .bold)
        case .caption, .caption2, .footnote: font(size: 12)
        default: font(size: 14)
        }
    }

    static func content(size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .default)
    }
}

/// The app's small, single-color brand mark. It stays legible in the menu bar
/// while the full rendered icon is used in onboarding and About.
struct NooksiBrandGlyph: View {
    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            Path { path in
                path.addRoundedRect(
                    in: CGRect(x: 0, y: side * 0.08, width: side, height: side * 0.84),
                    cornerSize: CGSize(width: side * 0.23, height: side * 0.23)
                )
                path.addRoundedRect(
                    in: CGRect(x: side * 0.31, y: -side * 0.03, width: side * 0.38, height: side * 0.34),
                    cornerSize: CGSize(width: side * 0.11, height: side * 0.11)
                )
                path.addRoundedRect(
                    in: CGRect(x: side * 0.30, y: side * 0.62, width: side * 0.40, height: side * 0.10),
                    cornerSize: CGSize(width: side * 0.05, height: side * 0.05)
                )
            }
            .fill(.foreground, style: FillStyle(eoFill: true))
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

struct NooksiAppIconView: View {
    let size: CGFloat

    var body: some View {
        Image(nsImage: NSApplication.shared.applicationIconImage)
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

extension DisplaySettings {
    mutating func apply(_ preset: AppearancePreset) {
        opacity = 1; shadowStrength = 0.30; materialStrength = 0.04
        gradientStrength = 0.035; coverGlow = 0.14; animationSpeed = 1; springIntensity = 0
        clamp()
    }
}

struct PremiumPressButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.975 : 1)
            .opacity(configuration.isPressed ? 0.72 : 1)
            .animation(reduceMotion ? nil : NooksiMotion.press, value: configuration.isPressed)
    }
}

struct NooksiSymbol: View {
    @Environment(\.isEnabled) private var isEnabled
    let name: String
    let role: NooksiControlRole
    var isActive = true
    var compact = false

    var body: some View {
        Image(systemName: name)
            .font(.system(
                size: NooksiControlTokens.symbolSize(for: role, compact: compact),
                weight: NooksiControlTokens.symbolWeight(for: role)
            ))
            // Hierarchical rendering deliberately softens secondary symbol
            // layers. Monochrome keeps small controls crisp while Color.primary
            // still adapts automatically to the current appearance.
            .symbolRenderingMode(.monochrome)
            .foregroundStyle(
                Color.primary.opacity(
                    NooksiControlTokens.symbolOpacity(
                        for: role,
                        isActive: isActive,
                        isEnabled: isEnabled
                    )
                )
            )
            .accessibilityHidden(true)
    }
}

struct NooksiGlassIconSurfaceModifier: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    let role: NooksiControlRole
    var compact = false

    func body(content: Content) -> some View {
        let diameter = NooksiControlTokens.diameter(for: role, compact: compact)
        let sizedContent = content
            .frame(width: diameter, height: diameter)
            .contentShape(Circle())

        if reduceTransparency {
            sizedContent.background(
                Color(nsColor: .windowBackgroundColor).opacity(contrast == .increased ? 1 : 0.95),
                in: Circle()
            )
        } else {
            sizedContent.glassEffect(
                NooksiControlTokens.controlGlass(for: role, contrast: contrast),
                in: Circle()
            )
        }
    }
}

struct NooksiGlassIconButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false

    let role: NooksiControlRole
    var compact = false

    func makeBody(configuration: Configuration) -> some View {
        let content = configuration.label
            .modifier(NooksiGlassIconSurfaceModifier(role: role, compact: compact))
        return content.scaleEffect(
            configuration.isPressed && isEnabled
                ? NooksiControlTokens.pressedScale
                : (hovering && isEnabled ? NooksiControlTokens.hoverScale : 1)
        )
        .brightness(hovering && isEnabled ? 0.045 : 0)
        .animation(reduceMotion ? nil : NooksiMotion.press, value: configuration.isPressed)
        .animation(reduceMotion ? nil : NooksiMotion.press, value: hovering)
        .onHover { hovering = $0 }
    }
}

extension View {
    func nooksiGlassIconSurface(role: NooksiControlRole, compact: Bool = false) -> some View {
        modifier(NooksiGlassIconSurfaceModifier(role: role, compact: compact))
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        let content = configuration.label.font(NooksiTypography.font(size: 13, weight: .semibold))
            .padding(.horizontal, 12).padding(.vertical, 8)
            .foregroundStyle(Color.primary.opacity(isEnabled ? 1 : NooksiControlTokens.disabledSymbolOpacity))

        return Group {
            if reduceTransparency {
                content.background(
                    Color(nsColor: .windowBackgroundColor).opacity(contrast == .increased ? 1 : 0.95),
                    in: RoundedRectangle(cornerRadius: PremiumDesignTokens.controlRadius, style: .continuous)
                )
            } else {
                content.glassEffect(
                    NooksiControlTokens.controlGlass(for: .primary, contrast: contrast),
                    in: RoundedRectangle(cornerRadius: PremiumDesignTokens.controlRadius, style: .continuous)
                )
            }
        }
        .scaleEffect(
            configuration.isPressed && isEnabled
                ? NooksiControlTokens.pressedScale
                : (hovering && isEnabled ? 1.012 : 1)
        )
        .brightness(hovering && isEnabled ? 0.035 : 0)
        .animation(reduceMotion ? nil : NooksiMotion.press, value: configuration.isPressed)
        .animation(reduceMotion ? nil : NooksiMotion.press, value: hovering)
        .onHover { hovering = $0 }
    }
}

struct PremiumSettingsGroupBoxStyle: GroupBoxStyle {
    func makeBody(configuration: Configuration) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            configuration.label
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(PremiumDesignTokens.secondary)
            configuration.content
                .font(NooksiTypography.content(size: 13))
                .foregroundStyle(PremiumDesignTokens.text)
        }
        .padding(14)
        .background(PremiumDesignTokens.surface1, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(PremiumDesignTokens.hairline, lineWidth: 0.7)
        }
    }
}

struct ModuleGlyph: View {
    let module: NotchModule
    var isActive = true
    private var symbol: String {
        switch module {
        case .media: "play.fill"
        case .shelf: "tray.full.fill"
        case .screenshots: "camera.viewfinder"
        case .agenda: "calendar"
        }
    }

    var body: some View {
        NooksiSymbol(name: symbol, role: .navigation, isActive: isActive)
            .frame(width: 18, height: 18)
            .accessibilityHidden(true)
    }
}

struct NooksiProgress: View {
    let value: Double
    var tint: Color = PremiumDesignTokens.interactive

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.13))
                Capsule()
                    .fill(tint)
                    .frame(width: geometry.size.width * min(1, max(0, value)))
            }
        }
        .frame(height: 3)
        .accessibilityValue("\(Int(min(1, max(0, value)) * 100))%")
    }
}

struct NooksiSegments<Value: Hashable>: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    let values: [Value]
    @Binding var selection: Value
    let title: (Value) -> String

    var body: some View {
        GlassEffectContainer(spacing: 4) {
            HStack(spacing: 4) {
                ForEach(values, id: \.self) { value in
                    Button { selection = value } label: {
                        Text(title(value)).font(NooksiTypography.font(size: 13, weight: .semibold))
                            .lineLimit(1).padding(.horizontal, 8).frame(maxWidth: .infinity).frame(height: 32)
                            .foregroundStyle(Color.primary.opacity(selection == value ? 1 : 0.82))
                            .background {
                                if selection == value {
                                    if reduceTransparency {
                                        RoundedRectangle(cornerRadius: PremiumDesignTokens.controlRadius, style: .continuous)
                                            .fill(Color.primary.opacity(0.14))
                                    } else {
                                        Color.clear.glassEffect(
                                            NooksiControlTokens.controlGlass(for: .navigation, contrast: contrast),
                                            in: RoundedRectangle(cornerRadius: PremiumDesignTokens.controlRadius, style: .continuous)
                                        )
                                    }
                                }
                            }
                    }.buttonStyle(PremiumPressButtonStyle())
                        .accessibilityAddTraits(selection == value ? .isSelected : [])
                }
            }
        }
        .padding(4)
        .nooksiGlassSurface(cornerRadius: 12, strength: 0.04)
    }
}

struct NooksiGlassSurface: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    let cornerRadius: CGFloat
    let strength: Double

    func body(content: Content) -> some View {
        if reduceTransparency {
            content
                .background(
                    Color(nsColor: .windowBackgroundColor).opacity(contrast == .increased ? 0.98 : 0.94),
                    in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                )
        } else {
            content
                .glassEffect(
                    NooksiControlTokens.surfaceGlass(contrast: contrast, strength: strength),
                    in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                )
        }
    }
}

extension View {
    func nooksiGlassSurface(cornerRadius: CGFloat = PremiumDesignTokens.glassRadius, strength: Double = 0.08) -> some View {
        modifier(NooksiGlassSurface(cornerRadius: cornerRadius, strength: strength))
    }
}

struct ArtworkPalette: Equatable, Sendable {
    let red: Double
    let green: Double
    let blue: Double

    static let fallback = ArtworkPalette(red: 0.58, green: 0.62, blue: 0.70)
    var color: Color { Color(red: red, green: green, blue: blue) }
}

@MainActor
final class ArtworkPaletteResolver {
    static let shared = ArtworkPaletteResolver()
    private var cache: [String: ArtworkPalette] = [:]

    func palette(for identifier: String, data: Data?) -> ArtworkPalette {
        if let cached = cache[identifier] { return cached }
        guard let palette = Self.extract(from: data) else { return .fallback }
        if cache.count >= 32, let oldestKey = cache.keys.first { cache.removeValue(forKey: oldestKey) }
        cache[identifier] = palette
        return palette
    }

    static func constrained(red: Double, green: Double, blue: Double) -> ArtworkPalette {
        let color = NSColor(
            deviceRed: min(max(red, 0), 1),
            green: min(max(green, 0), 1),
            blue: min(max(blue, 0), 1),
            alpha: 1
        )
        var hue: CGFloat = 0
        var saturation: CGFloat = 0
        var brightness: CGFloat = 0
        var alpha: CGFloat = 0
        color.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
        let constrainedSaturation: CGFloat = saturation < 0.04
            ? 0
            : min(max(saturation, 0.18), 0.58)
        let output = NSColor(
            deviceHue: hue,
            saturation: constrainedSaturation,
            brightness: min(max(brightness, 0.55), 0.78),
            alpha: 1
        ).usingColorSpace(.deviceRGB) ?? color
        return ArtworkPalette(red: output.redComponent, green: output.greenComponent, blue: output.blueComponent)
    }

    private static func extract(from data: Data?) -> ArtworkPalette? {
        guard let data, let image = NSImage(data: data),
              let bitmap = NSBitmapImageRep(
                bitmapDataPlanes: nil,
                pixelsWide: 12,
                pixelsHigh: 12,
                bitsPerSample: 8,
                samplesPerPixel: 4,
                hasAlpha: true,
                isPlanar: false,
                colorSpaceName: .deviceRGB,
                bytesPerRow: 0,
                bitsPerPixel: 0
              ) else { return nil }

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        image.draw(in: NSRect(x: 0, y: 0, width: 12, height: 12), from: .zero, operation: .copy, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()

        var red = 0.0
        var green = 0.0
        var blue = 0.0
        var weightTotal = 0.0
        for x in 0..<12 {
            for y in 0..<12 {
                guard let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB), color.alphaComponent > 0.1 else { continue }
                let maximum = max(color.redComponent, color.greenComponent, color.blueComponent)
                let minimum = min(color.redComponent, color.greenComponent, color.blueComponent)
                let luminance = 0.2126 * color.redComponent + 0.7152 * color.greenComponent + 0.0722 * color.blueComponent
                guard luminance > 0.04, luminance < 0.96 else { continue }
                let weight = 0.35 + (maximum - minimum)
                red += color.redComponent * weight
                green += color.greenComponent * weight
                blue += color.blueComponent * weight
                weightTotal += weight
            }
        }
        guard weightTotal > 0 else { return nil }
        return constrained(red: red / weightTotal, green: green / weightTotal, blue: blue / weightTotal)
    }
}
