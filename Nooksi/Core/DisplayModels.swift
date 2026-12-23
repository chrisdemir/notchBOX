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
    case clock
    case shortcuts([NotchModule])
}

enum AmbientNotchResolver {
    /// Paused media gives way to the agenda after this time, but stays
    /// available in the opened island for as long as its player reports it.
    static let pausedMediaLifetime: TimeInterval = 300
    static let agendaHorizon: TimeInterval = 12 * 3_600

    static func resolve(
        mode: AmbientNotchMode,
        hasPhysicalNotch: Bool,
        media: MediaSnapshot,
        mediaPausedSince: Date? = nil,
        events: [CalendarEventSnapshot],
        enabledModules: [NotchModule],
        now: Date
    ) -> AmbientNotchContent? {
        guard !hasPhysicalNotch, mode != .off else { return nil }
        let hasMedia = !media.title.isEmpty && enabledModules.contains(.media)
        let isRecent = media.isPlaying
            || (mediaPausedSince.map { now.timeIntervalSince($0) < pausedMediaLifetime } ?? true)
        let event = AgendaLogic.next(events, now: now)
            .flatMap { $0.start.timeIntervalSince(now) < agendaHorizon ? $0 : nil }
        switch mode {
        case .smart:
            if hasMedia, isRecent { return .media(media) }
            return event.map { .agenda($0) } ?? .clock
        case .media: return hasMedia ? .media(media) : .clock
        case .agenda: return event.map { .agenda($0) } ?? .clock
        case .shortcuts: return enabledModules.isEmpty ? .clock : .shortcuts(enabledModules)
        case .off: return nil
        }
    }
}

struct DisplaySettings: Codable, Equatable {
    var idleHeight: Double = 30
    /// Follows the real menu-bar height instead of `idleHeight`.
    var matchesMenuBar: Bool = true
    var activationHeight: Double = 8
    var expandedScale: Double = 1
    var artificialShape: ArtificialShape = .notch
    var artificialNotchVisible: Bool = true
    var artificialNotchWidth: Double = 320
    var ambientNotchMode: AmbientNotchMode = .smart
    var shoulderWidth: Double = 12
    var shoulderDepth: Double = 12
    var cornerRadius: Double = 28
    var opacity: Double = 1
    var shadowStrength: Double = 0.34
    var animationSpeed: Double = 1
    var springIntensity: Double = 0.08
    var expandedWidth: Double = 640
    var expandedHeight: Double = 222
    var materialStrength: Double = 0.08
    var gradientStrength: Double = 0.045
    var coverGlow: Double = 0.22

    init() {}

    private enum CodingKeys: String, CodingKey {
        case idleHeight, matchesMenuBar, activationHeight, expandedScale, artificialShape, artificialNotchVisible, artificialNotchWidth, ambientNotchMode
        case shoulderWidth, shoulderDepth, cornerRadius, opacity, shadowStrength, animationSpeed, springIntensity
        case expandedWidth, expandedHeight, materialStrength, gradientStrength, coverGlow
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        idleHeight = try values.decodeIfPresent(Double.self, forKey: .idleHeight) ?? 30
        matchesMenuBar = try values.decodeIfPresent(Bool.self, forKey: .matchesMenuBar) ?? true
        activationHeight = try values.decodeIfPresent(Double.self, forKey: .activationHeight) ?? 8
        expandedScale = try values.decodeIfPresent(Double.self, forKey: .expandedScale) ?? 1
        artificialShape = try values.decodeIfPresent(ArtificialShape.self, forKey: .artificialShape) ?? .notch
        artificialNotchVisible = try values.decodeIfPresent(Bool.self, forKey: .artificialNotchVisible) ?? true
        artificialNotchWidth = try values.decodeIfPresent(Double.self, forKey: .artificialNotchWidth) ?? 320
        ambientNotchMode = try values.decodeIfPresent(AmbientNotchMode.self, forKey: .ambientNotchMode) ?? .smart
        shoulderWidth = try values.decodeIfPresent(Double.self, forKey: .shoulderWidth) ?? 12
        shoulderDepth = try values.decodeIfPresent(Double.self, forKey: .shoulderDepth) ?? 12
        cornerRadius = try values.decodeIfPresent(Double.self, forKey: .cornerRadius) ?? 28
        opacity = try values.decodeIfPresent(Double.self, forKey: .opacity) ?? 1
        shadowStrength = try values.decodeIfPresent(Double.self, forKey: .shadowStrength) ?? 0.34
        animationSpeed = try values.decodeIfPresent(Double.self, forKey: .animationSpeed) ?? 1
        springIntensity = try values.decodeIfPresent(Double.self, forKey: .springIntensity) ?? 0.08
        expandedWidth = try values.decodeIfPresent(Double.self, forKey: .expandedWidth) ?? 640
        expandedHeight = try values.decodeIfPresent(Double.self, forKey: .expandedHeight) ?? 222
        materialStrength = try values.decodeIfPresent(Double.self, forKey: .materialStrength) ?? 0.08
        gradientStrength = try values.decodeIfPresent(Double.self, forKey: .gradientStrength) ?? 0.045
        coverGlow = try values.decodeIfPresent(Double.self, forKey: .coverGlow) ?? 0.22
        clamp()
    }

    mutating func clamp() {
        idleHeight = idleHeight.clamped(to: 0...44)
        activationHeight = activationHeight.clamped(to: 4...40)
        expandedScale = expandedScale.clamped(to: 0.75...1.35)
        artificialNotchWidth = artificialNotchWidth.clamped(to: 140...420)
        shoulderWidth = shoulderWidth.clamped(to: 8...42)
        shoulderDepth = shoulderDepth.clamped(to: 4...28)
        cornerRadius = cornerRadius.clamped(to: 14...38)
        opacity = opacity.clamped(to: 0.72...1)
        shadowStrength = shadowStrength.clamped(to: 0...0.7)
        animationSpeed = animationSpeed.clamped(to: 0.6...1.8)
        springIntensity = springIntensity.clamped(to: 0...0.22)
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

    /// Height of the menu bar on this display, also while it is auto-hidden.
    var menuBarHeight: CGFloat {
        let visible = screen.frame.maxY - screen.visibleFrame.maxY
        return visible > 5 ? visible : max(24, NSStatusBar.system.thickness)
    }

    func notchSize(settings: DisplaySettings) -> CGSize {
        if hasPhysicalNotch { return .init(width: notchWidth, height: max(1, screen.safeAreaInsets.top)) }
        let height = settings.matchesMenuBar ? menuBarHeight : CGFloat(settings.idleHeight)
        return .init(width: CGFloat(settings.artificialNotchWidth), height: height)
    }

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id && lhs.hasPhysicalNotch == rhs.hasPhysicalNotch }
}

/// Fixed measures of the open island, in steps of four points.
enum IslandLayout {
    static let top: CGFloat = 8
    static let navigationHeight: CGFloat = 26
    static let navigationSpacing: CGFloat = 10
    static let bottom: CGFloat = 16
    /// Where the content below the navigation starts.
    static let contentTop = top + navigationHeight + navigationSpacing
    static let todayWidth: CGFloat = 188
    static let columnSpacing: CGFloat = 20
    static let shelfColumns = 5
    static let clipboardColumns = 4

    static func horizontalPadding(shoulderWidth: Double) -> CGFloat { CGFloat(shoulderWidth) + 16 }

    /// Playback time and buttons keep their size; the cover takes the rest.
    static func coverHeight(islandHeight: CGFloat) -> CGFloat {
        min(max(islandHeight - contentTop - bottom - 84, 56), 150)
    }
}

/// The calendar is exactly as tall as what it shows.
enum AgendaLayout {
    static let headerHeight: CGFloat = 26
    static let weekHeight: CGFloat = 44
    static let rowHeight: CGFloat = 42
    static let rowSpacing: CGFloat = 4
    static let spacing: CGFloat = 8
    static let monthRowHeight: CGFloat = 26
    static let maximumHeight: CGFloat = 320
    static let messageHeight: CGFloat = 160

    static func height(isMonth: Bool, eventCount: Int, weeks: Int) -> CGFloat {
        let base = IslandLayout.contentTop + headerHeight + spacing + IslandLayout.bottom
        if isMonth { return min(base + 16 + CGFloat(weeks) * monthRowHeight, maximumHeight) }
        let rows = eventCount == 0 ? 28 : CGFloat(eventCount) * rowHeight + CGFloat(eventCount - 1) * rowSpacing
        return min(base + weekHeight + spacing + rows, maximumHeight)
    }
}

/// Sizes of the visible island for every state. The panel around it never
/// resizes, so these values are only used for drawing and hit testing.
struct NotchGeometry: Equatable {
    static let screenMargin: CGFloat = 24
    /// Transparent room around the largest island for its shadow.
    static let shadowMargin: CGFloat = 44
    static let hoverGrowth = CGSize(width: 18, height: 5)
    /// Playback buttons in the closed island reach from edge to edge.
    static let idleControlWidth: CGFloat = 34
    static let idleControlInset: CGFloat = 4

    let size: CGSize
    let cornerRadius: CGFloat

    static func resolve(
        state: NotchState,
        isHovering: Bool = false,
        hasPhysicalNotch: Bool,
        notchSize: CGSize,
        settings: DisplaySettings,
        shelfRows: Int = 0,
        agendaHeight: CGFloat = AgendaLayout.maximumHeight,
        screenSize: CGSize = .init(width: 10_000, height: 10_000)
    ) -> Self {
        let requested: CGSize
        switch state {
        case .idle:
            let grows = isHovering && !hasPhysicalNotch && notchSize.height > 0
            requested = .init(
                width: notchSize.width + (grows ? hoverGrowth.width : 0),
                height: notchSize.height + (grows ? hoverGrowth.height : 0)
            )
        case .glance:
            let width = max(360, hasPhysicalNotch ? notchSize.width + 120 : 0)
            requested = .init(width: width, height: 74 + (hasPhysicalNotch ? notchSize.height : 0))
        case .expanded(let module):
            let scale = CGFloat(settings.expandedScale)
            let height: CGFloat = switch module {
            case .media: CGFloat(settings.expandedHeight)
            case .shelf: shelfRows > 1 ? 316 : 212
            case .screenshots: 214
            case .agenda: agendaHeight
            }
            requested = .init(
                width: max(460, max(hasPhysicalNotch ? notchSize.width + 280 : 0, CGFloat(settings.expandedWidth) * scale)),
                height: max(150, module == .media ? height * scale : height)
            )
        }
        let size = CGSize(
            width: min(requested.width, max(1, screenSize.width - screenMargin * 2)),
            height: min(requested.height, max(1, screenSize.height - screenMargin))
        )
        let radius: CGFloat = switch state {
        case .idle: min(CGFloat(settings.cornerRadius) * 0.46, size.height * 0.5)
        case .glance: min(CGFloat(settings.cornerRadius) * 0.86, size.height * 0.4)
        case .expanded: CGFloat(settings.cornerRadius)
        }
        return .init(size: size, cornerRadius: radius)
    }

    /// The constant panel size: the largest island plus room for its shadow.
    static func panelSize(
        hasPhysicalNotch: Bool,
        notchSize: CGSize,
        settings: DisplaySettings,
        screenSize: CGSize
    ) -> CGSize {
        let sizes = NotchModule.allCases.map {
            resolve(
                state: .expanded($0), hasPhysicalNotch: hasPhysicalNotch, notchSize: notchSize,
                settings: settings, shelfRows: .max, screenSize: screenSize
            ).size
        }
        return .init(
            width: (sizes.map(\.width).max() ?? 0) + shadowMargin * 2,
            height: (sizes.map(\.height).max() ?? 0) + shadowMargin
        )
    }
}

/// Decides whether the pointer is on the island. Entering requires touching the
/// visible shape; leaving requires a clear distance, so the edge never flickers.
struct PointerRegion: Equatable {
    static let exitTolerance: CGFloat = 10
    static let dragReach: CGFloat = 28

    var topCenter: CGPoint
    var size: CGSize
    var shoulderWidth: CGFloat
    /// Reach below the screen edge when the island itself is invisible.
    var minimumHeight: CGFloat = 0
    /// Width at the trailing edge that belongs to the playback buttons. Resting
    /// there must not open the island.
    var controlsWidth: CGFloat = 0

    func isOnControls(_ point: CGPoint) -> Bool {
        controlsWidth > 0 && point.x >= topCenter.x + size.width / 2 - controlsWidth
    }

    func contains(_ point: CGPoint, wasInside: Bool, isDragging: Bool = false) -> Bool {
        let height = max(size.height, minimumHeight)
        let outset = isDragging ? Self.dragReach : (wasInside ? Self.exitTolerance : 0)
        let inset = wasInside || isDragging ? 0 : shoulderWidth * 0.5
        let halfWidth = max(0, size.width / 2 - inset) + outset
        // The pointer rests exactly on, or a hair above, the top screen edge.
        return abs(point.x - topCenter.x) <= halfWidth
            && point.y <= topCenter.y + 2
            && point.y >= topCenter.y - height - outset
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
