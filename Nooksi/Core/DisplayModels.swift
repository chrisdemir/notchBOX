import AppKit
import CoreGraphics
import Foundation
import IOKit

enum DisplayTarget: String, Codable, CaseIterable, Identifiable {
    case automatic, main, builtIn, pointer
    var id: String { rawValue }
}

enum ArtificialShape: String, Codable, CaseIterable, Identifiable {
    case notch, island, pill
    var id: String { rawValue }
}

enum AmbientNotchMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case smart, media, agenda, shortcuts, off
    var id: String { rawValue }
    var title: String {
        switch self {
        case .smart: "Smart"
        case .media: "Medien"
        case .agenda: "Agenda"
        case .shortcuts: "Shortlinks"
        case .off: "Aus"
        }
    }
}

enum AmbientNotchContent: Equatable, Sendable {
    case media(MediaSnapshot)
    case agenda(CalendarEventSnapshot)
    case shortcuts([NotchModule])
}

enum AmbientNotchResolver {
    static func resolve(
        mode: AmbientNotchMode,
        hasPhysicalNotch: Bool,
        media: MediaSnapshot,
        events: [CalendarEventSnapshot],
        enabledModules: [NotchModule],
        now: Date
    ) -> AmbientNotchContent? {
        guard !hasPhysicalNotch, mode != .off else { return nil }
        switch mode {
        case .smart:
            return mediaContent(media) ?? agendaContent(events, now: now) ?? shortcutsContent(enabledModules)
        case .media:
            return mediaContent(media)
        case .agenda:
            return agendaContent(events, now: now)
        case .shortcuts:
            return shortcutsContent(enabledModules)
        case .off:
            return nil
        }
    }

    private static func mediaContent(_ media: MediaSnapshot) -> AmbientNotchContent? {
        guard !media.title.isEmpty else { return nil }
        return .media(media)
    }

    private static func agendaContent(_ events: [CalendarEventSnapshot], now: Date) -> AmbientNotchContent? {
        AgendaLogic.next(events, now: now).map { .agenda($0) }
    }

    private static func shortcutsContent(_ modules: [NotchModule]) -> AmbientNotchContent? {
        modules.isEmpty ? nil : .shortcuts(modules)
    }
}

struct DisplaySettings: Codable, Equatable {
    var idleHeight: Double = 30
    var activationHeight: Double = 8
    var compactScale: Double = 1
    var expandedScale: Double = 1
    var artificialShape: ArtificialShape = .pill
    var artificialNotchVisible: Bool = true
    var artificialNotchWidth: Double = 320
    var ambientNotchMode: AmbientNotchMode = .smart
    var shoulderWidth: Double = 30
    var shoulderDepth: Double = 16
    var cornerRadius: Double = 26
    var opacity: Double = 1
    var shadowStrength: Double = 0.34
    var animationSpeed: Double = 1
    var springIntensity: Double = 0.08
    var compactWidth: Double = 420
    var compactHeight: Double = 132
    var expandedWidth: Double = 680
    var expandedHeight: Double = 238
    var materialStrength: Double = 0.08
    var gradientStrength: Double = 0.045
    var coverGlow: Double = 0.22

    init() {}

    private enum CodingKeys: String, CodingKey {
        case idleHeight, activationHeight, compactScale, expandedScale, artificialShape, artificialNotchVisible, artificialNotchWidth, ambientNotchMode
        case shoulderWidth, shoulderDepth, cornerRadius, opacity, shadowStrength, animationSpeed, springIntensity
        case compactWidth, compactHeight, expandedWidth, expandedHeight, materialStrength, gradientStrength, coverGlow
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        idleHeight = try values.decodeIfPresent(Double.self, forKey: .idleHeight) ?? 30
        activationHeight = try values.decodeIfPresent(Double.self, forKey: .activationHeight) ?? 8
        compactScale = try values.decodeIfPresent(Double.self, forKey: .compactScale) ?? 1
        expandedScale = try values.decodeIfPresent(Double.self, forKey: .expandedScale) ?? 1
        artificialShape = try values.decodeIfPresent(ArtificialShape.self, forKey: .artificialShape) ?? .pill
        artificialNotchVisible = try values.decodeIfPresent(Bool.self, forKey: .artificialNotchVisible) ?? true
        artificialNotchWidth = try values.decodeIfPresent(Double.self, forKey: .artificialNotchWidth) ?? 320
        ambientNotchMode = try values.decodeIfPresent(AmbientNotchMode.self, forKey: .ambientNotchMode) ?? .smart
        shoulderWidth = try values.decodeIfPresent(Double.self, forKey: .shoulderWidth) ?? 30
        shoulderDepth = try values.decodeIfPresent(Double.self, forKey: .shoulderDepth) ?? 16
        cornerRadius = try values.decodeIfPresent(Double.self, forKey: .cornerRadius) ?? 26
        opacity = try values.decodeIfPresent(Double.self, forKey: .opacity) ?? 1
        shadowStrength = try values.decodeIfPresent(Double.self, forKey: .shadowStrength) ?? 0.34
        animationSpeed = try values.decodeIfPresent(Double.self, forKey: .animationSpeed) ?? 1
        springIntensity = try values.decodeIfPresent(Double.self, forKey: .springIntensity) ?? 0.08
        compactWidth = try values.decodeIfPresent(Double.self, forKey: .compactWidth) ?? 420
        compactHeight = try values.decodeIfPresent(Double.self, forKey: .compactHeight) ?? 132
        expandedWidth = try values.decodeIfPresent(Double.self, forKey: .expandedWidth) ?? 680
        expandedHeight = try values.decodeIfPresent(Double.self, forKey: .expandedHeight) ?? 238
        materialStrength = try values.decodeIfPresent(Double.self, forKey: .materialStrength) ?? 0.08
        gradientStrength = try values.decodeIfPresent(Double.self, forKey: .gradientStrength) ?? 0.045
        coverGlow = try values.decodeIfPresent(Double.self, forKey: .coverGlow) ?? 0.22
        clamp()
    }

    mutating func clamp() {
        idleHeight = idleHeight.clamped(to: 0...44)
        activationHeight = activationHeight.clamped(to: 4...40)
        compactScale = compactScale.clamped(to: 0.75...1.35)
        expandedScale = expandedScale.clamped(to: 0.75...1.35)
        artificialNotchWidth = artificialNotchWidth.clamped(to: 140...320)
        shoulderWidth = shoulderWidth.clamped(to: 8...42)
        shoulderDepth = shoulderDepth.clamped(to: 4...28)
        cornerRadius = cornerRadius.clamped(to: 14...38)
        opacity = opacity.clamped(to: 0.72...1)
        shadowStrength = shadowStrength.clamped(to: 0...0.7)
        animationSpeed = animationSpeed.clamped(to: 0.6...1.8)
        springIntensity = springIntensity.clamped(to: 0...0.22)
        compactWidth = compactWidth.clamped(to: 340...560)
        compactHeight = compactHeight.clamped(to: 128...180)
        expandedWidth = expandedWidth.clamped(to: 520...1000)
        expandedHeight = expandedHeight.clamped(to: 190...420)
        materialStrength = materialStrength.clamped(to: 0...0.35)
        gradientStrength = gradientStrength.clamped(to: 0...0.18)
        coverGlow = coverGlow.clamped(to: 0...0.6)
    }
}

private extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self { min(max(self, range.lowerBound), range.upperBound) }
}

struct DisplayProfile: Identifiable, Equatable {
    let id: String
    let screen: NSScreen
    let hasPhysicalNotch: Bool
    let notchWidth: CGFloat

    static func make(screen: NSScreen) -> DisplayProfile {
        let number = screen.deviceDescription[.init("NSScreenNumber")] as? CGDirectDisplayID ?? 0
        let uuid = CGDisplayCreateUUIDFromDisplayID(number).map { CFUUIDCreateString(nil, $0.takeRetainedValue()) as String } ?? "display-\(number)"
        let hasNotch = screen.safeAreaInsets.top > 0 && screen.auxiliaryTopLeftArea != nil && screen.auxiliaryTopRightArea != nil
        let width: CGFloat
        if let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            width = max(0, right.minX - left.maxX)
        } else {
            width = 180
        }
        return .init(id: uuid, screen: screen, hasPhysicalNotch: hasNotch, notchWidth: max(140, width))
    }

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id && lhs.hasPhysicalNotch == rhs.hasPhysicalNotch }
}

struct NotchGeometry: Equatable {
    static let horizontalScreenMargin: CGFloat = 24
    static let verticalScreenMargin: CGFloat = 24

    let size: CGSize
    let cornerRadius: CGFloat
    let hitHeight: CGFloat
    let hitWidth: CGFloat

    static func resolve(state: NotchState, display: DisplayProfile, settings: DisplaySettings, shelfItemCount: Int = 0) -> Self {
        resolve(
            state: state,
            hasPhysicalNotch: display.hasPhysicalNotch,
            notchWidth: display.notchWidth,
            physicalNotchHeight: display.screen.safeAreaInsets.top,
            settings: settings,
            shelfItemCount: shelfItemCount,
            screenVisibleSize: display.screen.visibleFrame.size
        )
    }

    static func resolve(
        state: NotchState,
        hasPhysicalNotch: Bool,
        notchWidth: CGFloat,
        physicalNotchHeight: CGFloat,
        settings: DisplaySettings,
        shelfItemCount: Int = 0,
        screenVisibleSize: CGSize = .init(
            width: CGFloat.greatestFiniteMagnitude,
            height: CGFloat.greatestFiniteMagnitude
        )
    ) -> Self {
        let scale: CGFloat
        let requestedSize: CGSize
        let minimumSize: CGSize
        switch state {
        case .idle:
            let height = hasPhysicalNotch ? max(physicalNotchHeight, 1) : CGFloat(settings.idleHeight)
            let width = hasPhysicalNotch ? notchWidth : CGFloat(settings.artificialNotchWidth)
            requestedSize = .init(width: width, height: height)
            minimumSize = .zero
            scale = 1
        case .glance:
            requestedSize = .init(width: 320, height: 72)
            minimumSize = .init(width: 260, height: 64)
            scale = 1
        case .compact:
            scale = settings.compactScale
            requestedSize = .init(width: CGFloat(settings.compactWidth) * scale, height: CGFloat(settings.compactHeight) * scale)
            minimumSize = .init(
                width: hasPhysicalNotch ? max(320, notchWidth + 280) : 320,
                height: 104
            )
        case .expanded(let module):
            scale = settings.expandedScale
            let baseHeight: CGFloat
            switch module {
            case .media:
                baseHeight = CGFloat(settings.expandedHeight)
            case .shelf:
                if shelfItemCount == 0 { baseHeight = 172 }
                else if shelfItemCount <= 5 { baseHeight = 226 }
                else { baseHeight = 306 }
            case .screenshots:
                baseHeight = 270
            case .agenda:
                baseHeight = 500
            }
            requestedSize = .init(width: CGFloat(settings.expandedWidth) * scale, height: baseHeight * scale)
            minimumSize = .init(
                width: hasPhysicalNotch ? max(420, notchWidth + 280) : 420,
                height: module == .media ? 196 : 168
            )
        }

        let maximumSize = CGSize(
            width: max(1, screenVisibleSize.width - horizontalScreenMargin * 2),
            height: max(1, screenVisibleSize.height - verticalScreenMargin)
        )
        let size = CGSize(
            width: min(max(requestedSize.width, minimumSize.width), maximumSize.width),
            height: min(max(requestedSize.height, minimumSize.height), maximumSize.height)
        )
        let idle = state == .idle
        let minimumIdleHitHeight: CGFloat = hasPhysicalNotch ? size.height + 18 : 40
        return .init(
            size: size,
            cornerRadius: max(12, min(CGFloat(settings.cornerRadius), size.height * 0.34)),
            // The setting is an invisible extension below the visible idle
            // shape. It must include the physical notch itself as well.
            hitHeight: idle
                ? min(maximumSize.height, max(minimumIdleHitHeight, size.height + CGFloat(settings.activationHeight)))
                : size.height,
            hitWidth: idle ? min(maximumSize.width, max(360, size.width + 160)) : size.width
        )
    }
}

enum NotchLayoutClass: Equatable {
    case narrow, regular, wide
}

/// The shared layout contract used by the panel shell and all module content.
/// NSScreen and SwiftUI both report logical points, so backing scale must not be
/// applied a second time.
struct NotchLayoutMetrics: Equatable {
    let containerSize: CGSize
    let layoutClass: NotchLayoutClass
    let outerPadding: CGFloat
    let horizontalPadding: CGFloat
    let surfaceSpacing: CGFloat
    let controlSpacing: CGFloat
    let dockHeight: CGFloat = 28

    var contentSize: CGSize {
        .init(
            width: max(0, containerSize.width - horizontalPadding * 2),
            height: max(0, containerSize.height - outerPadding * 2)
        )
    }

    var moduleContentSize: CGSize {
        .init(
            width: contentSize.width,
            height: max(0, contentSize.height - dockHeight - surfaceSpacing)
        )
    }

    static func resolve(containerSize: CGSize, state: NotchState, shoulderWidth: CGFloat = 30) -> Self {
        let proposedPadding: CGFloat
        switch state {
        case .idle: proposedPadding = 0
        case .glance: proposedPadding = 12
        case .compact: proposedPadding = 14
        case .expanded: proposedPadding = 16
        }
        // Below the shoulder the notch path is narrower than the panel rect.
        // Keep controls inside that real black silhouette, including the lower
        // corner transition, rather than relying on rectangular panel padding.
        let provisionalHorizontalPadding = max(proposedPadding, shoulderWidth + max(8, proposedPadding * 0.5))
        let initialContentWidth = max(0, containerSize.width - provisionalHorizontalPadding * 2)
        let layoutClass: NotchLayoutClass = initialContentWidth < 360
            ? .narrow
            : (initialContentWidth >= 680 ? .wide : .regular)
        let padding: CGFloat
        let surfaceSpacing: CGFloat
        let controlSpacing: CGFloat
        switch layoutClass {
        case .narrow:
            padding = state == .idle ? 0 : 8
            surfaceSpacing = 4
            controlSpacing = 8
        case .regular:
            padding = proposedPadding
            surfaceSpacing = state.isExpanded ? 10 : 7
            controlSpacing = 14
        case .wide:
            padding = min(24, proposedPadding + 4)
            surfaceSpacing = 12
            controlSpacing = 18
        }
        return .init(
            containerSize: containerSize,
            layoutClass: layoutClass,
            outerPadding: padding,
            horizontalPadding: max(padding, shoulderWidth + max(8, padding * 0.5)),
            surfaceSpacing: surfaceSpacing,
            controlSpacing: controlSpacing
        )
    }
}

private extension NotchState {
    var isExpanded: Bool {
        if case .expanded = self { return true }
        return false
    }
}

enum DeviceIdentity {
    static var current: String {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPlatformExpertDevice"))
        defer { if service != 0 { IOObjectRelease(service) } }
        guard service != 0,
              let value = IORegistryEntryCreateCFProperty(service, "IOPlatformUUID" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? String
        else { return Host.current().localizedName ?? "local-mac" }
        return value
    }
}
