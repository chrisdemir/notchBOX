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

    static func surfaceOpacity(for role: NooksiControlRole, contrast: ColorSchemeContrast) -> Double {
        let base: Double = switch role {
        case .primary: 0.16
        case .secondary: 0.09
        case .navigation: 0.12
        case .tertiary: 0
        }
        return contrast == .increased ? base + 0.14 : base
    }
}

enum NooksiMotion {
    static let press = Animation.easeOut(duration: 0.11)
    static let content = Animation.easeInOut(duration: 0.22)
    static let crossfade = Animation.easeInOut(duration: 0.35)
    static let container = Animation.spring(response: 0.36, dampingFraction: 0.84)

    /// The one spring that moves the island. Springs retarget smoothly when the
    /// pointer leaves halfway through opening.
    static func island(speed: Double, springIntensity: Double) -> Animation {
        .spring(
            response: 0.38 / max(0.6, speed),
            dampingFraction: max(0.72, min(0.95, 0.86 - springIntensity * 0.5))
        )
    }
}

enum NooksiTypography {
    static func font(size: CGFloat, weight: Font.Weight = .medium, design: Font.Design = .default) -> Font {
        .system(size: max(11, size), weight: weight, design: design)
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
        .system(size: max(11, size), weight: weight, design: .default)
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
        gradientStrength = 0.035; coverGlow = 0.22; animationSpeed = 1; springIntensity = 0.08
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

struct NooksiIconSurfaceModifier: ViewModifier {
    @Environment(\.colorSchemeContrast) private var contrast
    let role: NooksiControlRole
    var compact = false
    var isHighlighted = false
    var customDiameter: CGFloat?

    func body(content: Content) -> some View {
        let diameter = customDiameter ?? NooksiControlTokens.diameter(for: role, compact: compact)
        let opacity = NooksiControlTokens.surfaceOpacity(for: role, contrast: contrast)
        content
            .frame(width: diameter, height: diameter)
            .background(Color.primary.opacity(opacity + (isHighlighted ? 0.10 : 0)), in: Circle())
            .contentShape(Circle())
    }
}

/// A quiet icon button: no frame at rest, a soft circle under the pointer.
struct NooksiIconButtonStyle: ButtonStyle {
    let role: NooksiControlRole
    var compact = false
    var diameter: CGFloat?

    func makeBody(configuration: Configuration) -> some View {
        Label(role: role, compact: compact, diameter: diameter, configuration: configuration)
    }

    private struct Label: View {
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @State private var hovering = false
        let role: NooksiControlRole
        let compact: Bool
        let diameter: CGFloat?
        let configuration: ButtonStyleConfiguration

        var body: some View {
            configuration.label
                .modifier(NooksiIconSurfaceModifier(role: role, compact: compact, isHighlighted: hovering && isEnabled, customDiameter: diameter))
                .scaleEffect(configuration.isPressed && isEnabled && !reduceMotion ? 0.90 : 1)
                .opacity(configuration.isPressed ? 0.75 : 1)
                .animation(reduceMotion ? nil : NooksiMotion.press, value: configuration.isPressed)
                .animation(reduceMotion ? nil : NooksiMotion.press, value: hovering)
                .onHover { hovering = $0 }
        }
    }
}

struct NooksiPillButtonStyle: ButtonStyle {
    var tint: Color?

    func makeBody(configuration: Configuration) -> some View { Label(tint: tint, configuration: configuration) }

    private struct Label: View {
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @Environment(\.colorSchemeContrast) private var contrast
        @State private var hovering = false
        let tint: Color?
        let configuration: ButtonStyleConfiguration

        var body: some View {
            configuration.label
                .font(NooksiTypography.font(size: 12, weight: .semibold))
                .lineLimit(1)
                .padding(.horizontal, 11)
                .frame(height: 26)
                .foregroundStyle(tint == nil ? AnyShapeStyle(Color.primary) : AnyShapeStyle(PremiumDesignTokens.interactiveForeground))
                .background(
                    (tint ?? Color.primary.opacity(contrast == .increased ? 0.24 : 0.11))
                        .opacity(1),
                    in: Capsule()
                )
                .brightness(hovering && isEnabled ? 0.08 : 0)
                .opacity(isEnabled ? (configuration.isPressed ? 0.7 : 1) : NooksiControlTokens.disabledSymbolOpacity)
                .contentShape(Capsule())
                .animation(reduceMotion ? nil : NooksiMotion.press, value: hovering)
                .onHover { hovering = $0 }
        }
    }
}

extension View {
    func nooksiIconSurface(role: NooksiControlRole, compact: Bool = false) -> some View {
        modifier(NooksiIconSurfaceModifier(role: role, compact: compact))
    }
}

extension View {
    /// Dims a symbol as a whole. Colours with opacity would dim the layers of
    /// different symbols unevenly.
    func quietSymbol(isActive: Bool = false) -> some View {
        symbolRenderingMode(.monochrome).foregroundStyle(Color.white).opacity(isActive ? 1 : 0.55)
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(NooksiTypography.font(size: 13, weight: .semibold))
            .padding(.horizontal, 14).padding(.vertical, 7)
            .foregroundStyle(Color.primary.opacity(isEnabled ? 1 : NooksiControlTokens.disabledSymbolOpacity))
            .background(Color.primary.opacity(contrast == .increased ? 0.28 : 0.15), in: Capsule())
            .opacity(configuration.isPressed ? 0.72 : 1)
            .animation(reduceMotion ? nil : NooksiMotion.press, value: configuration.isPressed)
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var namespace
    let values: [Value]
    @Binding var selection: Value
    let title: (Value) -> String

    var body: some View {
        HStack(spacing: 2) {
            ForEach(values, id: \.self) { value in
                Button { selection = value } label: {
                    Text(title(value)).font(NooksiTypography.font(size: 12, weight: .semibold))
                        .lineLimit(1).padding(.horizontal, 8).frame(maxWidth: .infinity).frame(height: 24)
                        .foregroundStyle(Color.primary.opacity(selection == value ? 1 : 0.62))
                        .background {
                            if selection == value {
                                Capsule().fill(Color.primary.opacity(0.16))
                                    .matchedGeometryEffect(id: "selection", in: namespace)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selection == value ? .isSelected : [])
            }
        }
        .padding(2)
        .background(Color.primary.opacity(0.07), in: Capsule())
        .animation(reduceMotion ? nil : NooksiMotion.container, value: selection)
    }
}

extension View {
    func nooksiSurface(cornerRadius: CGFloat = PremiumDesignTokens.cardRadius) -> some View {
        background(PremiumDesignTokens.surface2, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}

/// A thin slider that thickens under the pointer, in the colour of the cover.
struct NooksiSlider: View {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let value: Double
    var tint: Color = PremiumDesignTokens.interactive
    let label: String
    /// Called with `isFinal == true` when the pointer is released.
    let changed: (_ value: Double, _ isFinal: Bool) -> Void
    @State private var hovering = false
    @State private var isDragging = false

    var body: some View {
        GeometryReader { proxy in
            let width = max(proxy.size.width, 1)
            let isActive = isEnabled && (hovering || isDragging)
            Capsule()
                .fill(Color.white.opacity(0.17))
                .overlay(alignment: .leading) {
                    Rectangle().fill(tint).frame(width: width * min(max(value, 0), 1))
                }
                .clipShape(Capsule())
                .frame(height: isActive ? 8 : 5)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { gesture in
                            isDragging = true
                            changed(min(max(gesture.location.x / width, 0), 1), false)
                        }
                        .onEnded { gesture in
                            isDragging = false
                            changed(min(max(gesture.location.x / width, 0), 1), true)
                        }
                )
                .animation(reduceMotion ? nil : NooksiMotion.press, value: isActive)
        }
        .frame(height: 16)
        .onHover { hovering = $0 }
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityValue("\(Int(min(1, max(0, value)) * 100)) %")
        .accessibilityAdjustableAction { direction in
            let step = direction == .increment ? 0.05 : -0.05
            changed(min(max(value + step, 0), 1), true)
        }
    }
}

/// Moving bars for playing media. Core Animation runs them in the window
/// server, so they cost this app no processor time.
struct EqualizerBars: NSViewRepresentable {
    let color: Color
    let isPlaying: Bool

    func makeNSView(context: Context) -> EqualizerBarsView { EqualizerBarsView() }
    func updateNSView(_ view: EqualizerBarsView, context: Context) {
        view.update(
            color: NSColor(color).cgColor,
            isAnimating: isPlaying && !context.environment.accessibilityReduceMotion
        )
    }
}

final class EqualizerBarsView: NSView {
    private static let levels: [[CGFloat]] = [
        [0.35, 0.9, 0.5, 1.0, 0.35], [0.8, 0.4, 1.0, 0.55, 0.8],
        [0.5, 1.0, 0.35, 0.75, 0.5], [0.9, 0.55, 0.8, 0.3, 0.9]
    ]
    private static let durations: [CFTimeInterval] = [1.05, 0.9, 1.2, 0.98]
    private let bars = (0..<4).map { _ in CALayer() }
    private var isAnimating = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        bars.forEach { layer?.addSublayer($0) }
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func update(color: CGColor, isAnimating: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        bars.forEach { $0.backgroundColor = color }
        CATransaction.commit()
        guard isAnimating != self.isAnimating else { return }
        self.isAnimating = isAnimating
        applyAnimations()
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let width: CGFloat = 2.5, gap: CGFloat = 2
        let total = width * 4 + gap * 3
        for (index, bar) in bars.enumerated() {
            bar.bounds = CGRect(x: 0, y: 0, width: width, height: bounds.height)
            bar.position = CGPoint(x: bounds.midX - total / 2 + width / 2 + CGFloat(index) * (width + gap), y: bounds.midY)
            bar.cornerRadius = width / 2
            if !isAnimating { bar.transform = CATransform3DMakeScale(1, 0.28, 1) }
        }
        CATransaction.commit()
    }

    // Layers lose their animations when the window is ordered out.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil { applyAnimations() }
    }

    private func applyAnimations() {
        for (index, bar) in bars.enumerated() {
            bar.removeAnimation(forKey: "level")
            bar.transform = CATransform3DMakeScale(1, 0.28, 1)
            guard isAnimating else { continue }
            let animation = CAKeyframeAnimation(keyPath: "transform.scale.y")
            animation.values = Self.levels[index]
            animation.duration = Self.durations[index]
            animation.repeatCount = .infinity
            animation.calculationMode = .cubic
            animation.isRemovedOnCompletion = false
            bar.add(animation, forKey: "level")
        }
    }
}

struct ArtworkPalette: Equatable, Sendable {
    let red: Double
    let green: Double
    let blue: Double

    static let fallback = ArtworkPalette(red: 0.86, green: 0.87, blue: 0.90)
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
            : min(max(saturation, 0.22), 0.68)
        let output = NSColor(
            deviceHue: hue,
            saturation: constrainedSaturation,
            brightness: min(max(brightness, 0.74), 0.94),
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

/// The decoded cover and its accent colour, resolved once per artwork.
struct ResolvedArtwork {
    var revision = ""
    var image: NSImage?
    var palette = ArtworkPalette.fallback
    var backdrop: CoverBackdrop?

    var aspectRatio: CGFloat {
        guard let image, image.size.height > 0 else { return 1 }
        return image.size.width / image.size.height
    }

    @MainActor
    static func resolve(_ media: MediaSnapshot) -> Self {
        guard let data = media.artworkData, let image = NSImage(data: data) else { return .init(revision: media.artworkRevision) }
        return .init(
            revision: media.artworkRevision, image: image,
            palette: ArtworkPaletteResolver.shared.palette(for: media.artworkRevision, data: data),
            backdrop: CoverBackdrop.make(from: image)
        )
    }
}

extension MediaSnapshot {
    var artworkRevision: String {
        let identity = artworkIdentifier ?? [title, artist].joined(separator: "\u{1F}")
        return "\(identity)|\(artworkData?.count ?? 0)"
    }
}
