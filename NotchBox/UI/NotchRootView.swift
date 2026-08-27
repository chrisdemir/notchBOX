import AppKit
import SwiftUI

struct NotchRootView: View {
    @ObservedObject var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var mediaNamespace

    var body: some View {
        Group {
            switch model.state {
            case .idle:
                if showIdleClock { ClockBadgeView(settings: model.settings.clock, prominent: false) }
                else { Color.clear.contentShape(Rectangle()) }
            case .glance(let activity):
                GlanceView(activity: activity, media: model.media, systemAudio: model.systemAudio)
            case .compact(let module):
                moduleSurface(module, expanded: false)
            case .expanded(let module):
                moduleSurface(module, expanded: true)
            }
        }
        .padding(contentPadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(alignment: .top) { shell }
        .contentShape(isIdle ? AnyShape(Rectangle()) : AnyShape(notchShape))
        .onTapGesture {
            guard model.settings.clickEnabled else { return }
            switch model.state {
            case .compact, .expanded: break
            case .idle, .glance: model.send(.clicked)
            }
        }
        .animation(
            reduceMotion
                ? .linear(duration: 0.08)
                : .timingCurve(
                    0.22, 0.8, 0.2, 1,
                    duration: motionDuration / model.settings.displaySettings.animationSpeed
                ),
            value: model.state
        )
    }

    private var motionDuration: TimeInterval {
        switch model.state {
        case .idle: 0.21
        case .glance: 0.18
        case .compact: 0.28
        case .expanded: 0.32
        }
    }

    private var contentPadding: CGFloat {
        switch model.state {
        case .idle: 0
        case .glance: 12
        case .compact: 14
        case .expanded: 16
        }
    }

    private var shell: some View {
        ZStack {
            if !(isIdle && model.currentDisplayHasPhysicalNotch) {
                notchShape
                    .fill(
                        LinearGradient(
                            colors: [Color.black, Color(red: 0.012, green: 0.012, blue: 0.016)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
            }
            if !isIdle {
                notchShape
                    .fill(
                        LinearGradient(
                            colors: [.white.opacity(0.018), .clear, .black.opacity(0.12)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                notchShape
                    .stroke(Color.white.opacity(0.045), lineWidth: 0.75)
            }
        }
        .opacity(model.settings.displaySettings.opacity)
        .shadow(
            color: .black.opacity(isIdle ? 0 : model.settings.displaySettings.shadowStrength),
            radius: isIdle ? 0 : 22,
            y: isIdle ? 0 : 10
        )
        .frame(width: isIdle ? model.currentNotchWidth : nil, height: isIdle ? CGFloat(model.settings.displaySettings.idleHeight) : nil)
    }

    private var notchShape: NotchShape {
        NotchShape(
            radius: radius,
            shoulderWidth: CGFloat(model.settings.displaySettings.shoulderWidth),
            shoulderDepth: CGFloat(model.settings.displaySettings.shoulderDepth),
            style: shapeStyle
        )
    }

    private var isIdle: Bool {
        if case .idle = model.state { return true }
        return false
    }

    private var radius: CGFloat {
        switch model.state {
        case .idle: 8
        case .glance: 19
        case .compact: 25
        case .expanded: 30
        }
    }

    private var shapeStyle: ArtificialShape {
        if case .idle = model.state, !model.currentDisplayHasPhysicalNotch {
            model.settings.displaySettings.artificialShape
        } else {
            .notch
        }
    }

    private func moduleSurface(_ module: NotchModule, expanded: Bool) -> some View {
        VStack(spacing: expanded ? 10 : 7) {
            moduleDock(selected: module, expanded: expanded)

            ZStack {
                moduleContent(module, expanded: expanded)
                    .id("\(expanded ? "expanded" : "compact")-\(module.rawValue)")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .transition(.opacity.combined(with: .scale(scale: 0.985)))
            }
            .clipped()
        }
        .foregroundStyle(.white)
    }

    private func moduleDock(selected: NotchModule, expanded: Bool) -> some View {
        let modules = navigationModules
        let splitIndex = min(2, modules.count)
        let leadingModules = Array(modules.prefix(splitIndex))
        let trailingModules = Array(modules.dropFirst(splitIndex))

        return HStack(spacing: expanded ? 9 : 6) {
            ForEach(leadingModules, id: \.rawValue) { module in
                navigationButton(module, selected: selected, expanded: expanded)
            }

            Spacer(minLength: model.currentDisplayHasPhysicalNotch ? min(model.currentNotchWidth, expanded ? 220 : 150) : 8)

            ForEach(trailingModules, id: \.rawValue) { module in
                navigationButton(module, selected: selected, expanded: expanded)
            }

            dockTools(expanded: expanded)
        }
        .frame(height: 28)
        .padding(.horizontal, 2)
    }

    @ViewBuilder private func dockTools(expanded: Bool) -> some View {
        SettingsLink {
            Image(systemName: "gearshape")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white.opacity(0.34))
                .frame(width: 28, height: 28)
        }
        .buttonStyle(.plain)
        .help("Einstellungen")

        if expanded, model.settings.pinEnabled {
            Button { model.send(.pinToggled) } label: {
                Image(systemName: model.isPinned ? "pin.fill" : "pin")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(model.isPinned ? 0.9 : 0.34))
                    .frame(width: 28, height: 28)
                    .background(model.isPinned ? Color.white.opacity(0.1) : Color.clear, in: Circle())
            }
            .buttonStyle(.plain)
            .help(model.isPinned ? "Nicht mehr anheften" : "Anheften")
        }

        if expanded, model.isPinned {
            Button { model.send(.dismiss) } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.42))
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.plain)
            .help("Schließen")
        }
    }

    private var clockModule: FeatureModuleConfiguration { model.settings.module(.clock) }
    private var navigationModules: [NotchModule] {
        model.settings.modules.compactMap { configuration in
            guard configuration.isEnabled else { return nil }
            switch configuration.id {
            case .media: return .media
            case .files: return .shelf
            case .screenshots: return .screenshots
            case .clock: return .clock
            default: return nil
            }
        }
    }
    private func navigationIcon(_ module: NotchModule) -> String {
        switch module {
        case .media: "play.fill"
        case .shelf: "tray.full.fill"
        case .screenshots: "camera.viewfinder"
        case .clock: "clock.fill"
        }
    }
    private func navigationTitle(_ module: NotchModule) -> String {
        switch module {
        case .media: "Medien"
        case .shelf: "Ablage"
        case .screenshots: "Screenshot"
        case .clock: "Uhr"
        }
    }
    private var showIdleClock: Bool {
        clockModule.isEnabled && !model.currentDisplayHasPhysicalNotch &&
            model.settings.displaySettings.idleHeight >= 22 &&
            (model.settings.clock.placement == .idle || model.settings.clock.placement == .everywhere)
    }
    @ViewBuilder
    private func moduleContent(_ module: NotchModule, expanded: Bool) -> some View {
        switch module {
        case .media:
            MediaView(model: model, expanded: expanded, namespace: mediaNamespace)
        case .shelf:
            ShelfView(model: model, expanded: expanded)
        case .screenshots:
            ScreenshotModuleView(model: model, expanded: expanded)
        case .clock:
            ClockExpandedView(settings: model.settings.clock, expanded: expanded)
        }
    }

    private func navigationButton(_ module: NotchModule, selected: NotchModule, expanded: Bool) -> some View {
        let isSelected = module == selected
        return Button { navigate(to: module, selected: selected, expanded: expanded) } label: {
            Image(systemName: navigationIcon(module))
                .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(isSelected ? Color.white : Color.white.opacity(0.38))
                .frame(width: 30, height: 28)
                .background(isSelected ? Color.white.opacity(0.105) : Color.clear, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay(alignment: .bottom) {
                    Capsule()
                        .fill(Color.white.opacity(isSelected ? 0.72 : 0))
                        .frame(width: 9, height: 1.5)
                        .offset(y: 3)
                }
                .overlay(alignment: .topTrailing) {
                    if module == .shelf, !model.shelf.items.isEmpty {
                        Text("\(min(model.shelf.items.count, 99))")
                            .font(.system(size: 7, weight: .bold, design: .rounded))
                            .foregroundStyle(.black)
                            .frame(minWidth: 12, minHeight: 12)
                            .background(.white, in: Capsule())
                            .offset(x: 4, y: -3)
                    }
                }
        }
        .buttonStyle(.plain)
        .help(navigationTitle(module) + (isSelected && !expanded ? " vergrößern" : ""))
        .accessibilityLabel(navigationTitle(module))
    }

    private func navigate(to module: NotchModule, selected: NotchModule, expanded: Bool) {
        if expanded {
            model.send(.selectModule(module))
        } else if module == selected {
            model.send(.openExpanded(module))
        } else {
            model.send(.openCompact(module))
        }
    }
}

private struct ClockBadgeView: View {
    let settings: ClockSettings
    let prominent: Bool
    var body: some View {
        TimelineView(.periodic(from: .now, by: settings.showSeconds ? 1 : 60)) { context in
            Text(time(context.date))
                .font(.system(size: prominent ? 17 : 10, weight: .medium, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white.opacity(0.58))
                .accessibilityLabel(context.date.formatted(date: .omitted, time: .standard))
        }
    }
    private func time(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = settings.use24HourTime ? Locale(identifier: "de_DE") : Locale(identifier: "en_US")
        formatter.dateFormat = settings.use24HourTime
            ? (settings.showSeconds ? "HH:mm:ss" : "HH:mm")
            : (settings.showSeconds ? "h:mm:ss a" : "h:mm a")
        return formatter.string(from: date)
    }
}

struct NotchShape: Shape {
    var radius: CGFloat
    var shoulderWidth: CGFloat
    var shoulderDepth: CGFloat
    let style: ArtificialShape

    var animatableData: AnimatablePair<CGFloat, AnimatablePair<CGFloat, CGFloat>> {
        get { .init(radius, .init(shoulderWidth, shoulderDepth)) }
        set {
            radius = newValue.first
            shoulderWidth = newValue.second.first
            shoulderDepth = newValue.second.second
        }
    }

    func path(in rect: CGRect) -> Path {
        if style != .notch {
            let inset = rect.insetBy(dx: style == .island ? 2 : 1, dy: 2)
            return Path(roundedRect: inset, cornerRadius: style == .pill ? inset.height / 2 : radius)
        }
        let shoulder = min(max(shoulderWidth, 0), rect.width * 0.18)
        let depth = min(max(shoulderDepth, 0), rect.height * 0.42)
        let leftWall = rect.minX + shoulder
        let rightWall = rect.maxX - shoulder
        let bottomRadius = min(radius, max(0, (rect.height - depth) * 0.48), rect.width * 0.24)

        var path = Path()
        path.move(to: .init(x: 0, y: 0))
        path.addLine(to: .init(x: rect.maxX, y: 0))
        path.addCurve(
            to: .init(x: rightWall, y: depth),
            control1: .init(x: rect.maxX - shoulder * 0.55, y: 0),
            control2: .init(x: rightWall, y: depth * 0.35)
        )
        path.addLine(to: .init(x: rightWall, y: rect.maxY - bottomRadius))
        path.addCurve(
            to: .init(x: rightWall - bottomRadius, y: rect.maxY),
            control1: .init(x: rightWall, y: rect.maxY - bottomRadius * 0.4477),
            control2: .init(x: rightWall - bottomRadius * 0.4477, y: rect.maxY)
        )
        path.addLine(to: .init(x: leftWall + bottomRadius, y: rect.maxY))
        path.addCurve(
            to: .init(x: leftWall, y: rect.maxY - bottomRadius),
            control1: .init(x: leftWall + bottomRadius * 0.4477, y: rect.maxY),
            control2: .init(x: leftWall, y: rect.maxY - bottomRadius * 0.4477)
        )
        path.addLine(to: .init(x: leftWall, y: depth))
        path.addCurve(
            to: .init(x: 0, y: 0),
            control1: .init(x: leftWall, y: depth * 0.35),
            control2: .init(x: shoulder * 0.55, y: 0)
        )
        path.closeSubpath()
        return path
    }
}

private struct GlanceView: View {
    let activity: NotchActivity
    let media: MediaSnapshot
    let systemAudio: SystemAudioSnapshot

    var body: some View {
        HStack(spacing: 11) {
            artworkOrIcon
                .frame(width: 42, height: 42)
                .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                if !subtitle.isEmpty {
                    Text(subtitle).font(.caption).foregroundStyle(.white.opacity(0.52)).lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            if case .system(let kind, let value) = activity.kind,
               kind == .volume || kind == .brightness || kind == .battery {
                ProgressView(value: value).frame(width: 76).tint(.white)
            }
        }
        .foregroundStyle(.white)
    }

    @ViewBuilder private var artworkOrIcon: some View {
        if case .media = activity.kind, let data = media.artworkData, let image = NSImage(data: data) {
            Image(nsImage: image).resizable().scaledToFill()
        } else {
            ZStack {
                Color.white.opacity(0.09)
                Image(systemName: icon).font(.system(size: 18, weight: .semibold))
            }
        }
    }

    private var icon: String {
        switch activity.kind {
        case .media: "waveform"
        case .system(.volume, _): "speaker.wave.2.fill"
        case .system(.brightness, _): "sun.max.fill"
        case .system(.mute, _): "speaker.slash.fill"
        case .system(.keyboardBrightness, _): "keyboard.badge.ellipsis"
        case .system(.battery, let value): value < 0.2 ? "battery.25" : "battery.75"
        case .system(.charging, _): "battery.100percent.bolt"
        case .system(.audioDevice, _): "airplayaudio"
        case .files: "tray.and.arrow.down.fill"
        }
    }

    private var title: String {
        switch activity.kind {
        case .media(let title): title
        case .system(.volume, _): "Lautstärke"
        case .system(.brightness, _): "Helligkeit"
        case .system(.mute, _): "Stumm"
        case .system(.keyboardBrightness, _): "Tastaturbeleuchtung"
        case .system(.battery, let value): "Akku \(Int(value * 100)) %"
        case .system(.charging, let value): value > 0 ? "Laden begonnen" : "Laden beendet"
        case .system(.audioDevice, _): "Audioausgabe geändert"
        case .files(let count): "\(count) Datei(en) abgelegt"
        }
    }

    private var subtitle: String {
        switch activity.kind {
        case .media: media.artist
        case .system(.audioDevice, _): systemAudio.deviceName
        default: ""
        }
    }
}
