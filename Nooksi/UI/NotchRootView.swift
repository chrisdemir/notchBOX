import AppKit
import SwiftUI

struct NotchRootView: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var activities: ActivityCenter
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Namespace private var mediaNamespace
    @State private var showingActivityCenter = false
    @State private var isHoveringAmbientAction = false

    init(model: AppModel) {
        self.model = model
        _activities = ObservedObject(wrappedValue: model.activities)
    }

    var body: some View {
        GeometryReader { proxy in
            let layout = NotchLayoutMetrics.resolve(
                containerSize: proxy.size,
                state: model.state,
                shoulderWidth: CGFloat(model.settings.displaySettings.shoulderWidth)
            )
            rootContent(layout: layout)
        }
        .font(NooksiTypography.content(size: 14))
        .tint(PremiumDesignTokens.interactive)
    }

    private func rootContent(layout: NotchLayoutMetrics) -> some View {
        Group {
            switch model.state {
            case .idle:
                idleContent
            case .glance(let activity):
                ActivityGlanceView(model: model, fallback: activity)
            case .compact(let module):
                moduleSurface(module, expanded: false, layout: layout)
            case .expanded(let module):
                moduleSurface(module, expanded: true, layout: layout)
            }
        }
        // Idle has a larger invisible panel for reliable hover. Applying the
        // expanded-surface inset here shifts/overflows fixed notch content.
        .padding(.horizontal, isIdle ? 0 : layout.horizontalPadding)
        .padding(.vertical, layout.outerPadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(alignment: .top) {
            if !isIdle { shell }
        }
        .contentShape(isIdle ? AnyShape(Rectangle()) : AnyShape(notchShape))
        .onTapGesture {
            guard model.settings.clickEnabled else { return }
            switch model.state {
            case .compact, .expanded: break
            case .idle: handleIdleTap()
            case .glance: model.send(.clicked)
            }
        }
        .animation(
            reduceMotion
                ? .linear(duration: 0.08)
                : NooksiMotion.container(
                    speed: model.settings.displaySettings.animationSpeed,
                    springIntensity: model.settings.displaySettings.springIntensity
                ),
            value: model.state
        )
    }

    @ViewBuilder
    private var idleContent: some View {
        if let content = ambientContent, shouldDrawShell {
            ZStack {
                shell
                AmbientNotchContentView(
                    content: content,
                    width: model.currentNotchWidth,
                    height: model.currentNotchHeight,
                    shape: shapeStyle,
                    shoulderWidth: CGFloat(model.settings.displaySettings.shoulderWidth),
                    title: navigationTitle,
                    openModule: { model.send(.openExpanded($0)) },
                    toggleMediaPlayback: { model.mediaCommand(.playPause) },
                    nextMedia: { model.mediaCommand(.next) },
                    nextHoverChanged: { isInside in
                        isHoveringAmbientAction = isInside
                        // Entering the action cancels any timer that began at
                        // the top edge. AppKit decides whether hover may start
                        // again after leaving, based on the actual pointer Y.
                        if isInside { model.send(.hoverChanged(false)) }
                    }
                )
            }
            .frame(width: model.currentNotchWidth, height: model.currentNotchHeight)
            // The idle panel is deliberately larger than the drawn notch so
            // it has a forgiving hover target. Keep the visible content in
            // the real notch at the top instead of centering it in that
            // invisible interaction area.
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        } else {
            Color.clear.contentShape(Rectangle())
        }
    }

    private var shell: some View {
        ZStack {
            if shouldDrawShell {
                notchShape.fill(Color.black)

                if showsMediaArtwork, !reduceTransparency, let data = model.media.artworkData {
                    MediaArtworkBackground(
                        data: data,
                        revision: mediaArtworkRevision,
                        intensity: model.settings.displaySettings.gradientStrength,
                        glow: model.settings.displaySettings.coverGlow
                    )
                    .clipShape(notchShape)
                    .opacity(model.settings.displaySettings.opacity)
                } else {
                    notchShape
                        .fill(shellGradient)
                        .opacity(model.settings.displaySettings.opacity)
                }

                notchShape
                    .fill(topEdgeSeal)
            }
        }
        .shadow(
            color: .black.opacity(isIdle ? 0 : model.settings.displaySettings.shadowStrength),
            radius: isIdle ? 0 : 22,
            y: isIdle ? 0 : 10
        )
        .frame(width: isIdle ? model.currentNotchWidth : nil, height: isIdle ? model.currentNotchHeight : nil)
    }

    private var showsMediaArtwork: Bool {
        guard !model.media.title.isEmpty, model.media.artworkData != nil else { return false }
        switch model.state {
        case .compact(.media), .expanded(.media): return true
        default: return false
        }
    }

    private var mediaArtworkRevision: String {
        let identity = model.media.artworkIdentifier
            ?? [model.media.title, model.media.artist].joined(separator: "\u{1F}")
        guard let data = model.media.artworkData else { return identity + "|pending" }
        return "\(identity)|\(data.count)|\(Data(data.prefix(12)).base64EncodedString())|\(Data(data.suffix(12)).base64EncodedString())"
    }

    private var shellGradient: LinearGradient {
        LinearGradient(
            gradient: Gradient(stops: [
                .init(color: .black, location: 0),
                .init(color: .black, location: 0.38),
                .init(color: PremiumDesignTokens.midnightBottom, location: 0.72),
                .init(color: PremiumDesignTokens.midnightTop, location: 1)
            ]),
            startPoint: .top,
            endPoint: .bottom
        )
    }

    private var topEdgeSeal: LinearGradient {
        LinearGradient(
            gradient: Gradient(stops: [
                .init(color: .black, location: 0),
                .init(color: .black, location: 0.045),
                .init(color: .black.opacity(0.54), location: 0.095),
                .init(color: .clear, location: 0.17)
            ]),
            startPoint: .top,
            endPoint: .bottom
        )
    }

    private var shouldDrawShell: Bool {
        if isIdle, model.currentDisplayHasPhysicalNotch { return false }
        if isIdle, !model.currentDisplayHasPhysicalNotch, !model.settings.displaySettings.artificialNotchVisible { return false }
        return true
    }

    private var ambientContent: AmbientNotchContent? {
        AmbientNotchResolver.resolve(
            mode: model.settings.displaySettings.ambientNotchMode,
            hasPhysicalNotch: model.currentDisplayHasPhysicalNotch,
            media: model.media,
            events: model.calendar.events,
            enabledModules: navigationModules,
            now: Date()
        )
    }

    private func handleIdleTap() {
        // A Button inside a parent tap gesture can otherwise also trigger the
        // parent's open action in the same event cycle.
        guard !isHoveringAmbientAction else { return }
        switch ambientContent {
        case .media:
            model.send(.openExpanded(.media))
        case .agenda:
            model.send(.openExpanded(.agenda))
        case .shortcuts:
            break
        case nil:
            model.send(.clicked)
        }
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
        let requested = CGFloat(model.settings.displaySettings.cornerRadius)
        return switch model.state {
        case .idle: min(max(6, requested * 0.5), max(1, model.currentNotchHeight * 0.5))
        case .glance: max(12, requested * 0.72)
        case .compact: max(14, requested * 0.94)
        case .expanded: requested
        }
    }

    private var shapeStyle: ArtificialShape {
        if !model.currentDisplayHasPhysicalNotch {
            model.settings.displaySettings.artificialShape
        } else {
            .notch
        }
    }

    private func moduleSurface(_ module: NotchModule, expanded: Bool, layout: NotchLayoutMetrics) -> some View {
        VStack(spacing: module == .media ? 4 : layout.surfaceSpacing) {
            moduleDock(selected: module, expanded: expanded, layout: layout)

            ZStack {
                moduleContent(module, expanded: expanded, layout: layout)
                    .id("\(expanded ? "expanded" : "compact")-\(module.rawValue)")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .transition(.opacity.combined(with: .offset(y: -4)))
            }
            .clipped()
        }
        .foregroundStyle(.white)
    }

    private func moduleDock(selected: NotchModule, expanded: Bool, layout: NotchLayoutMetrics) -> some View {
        let modules = navigationModules
        return HStack(spacing: layout.layoutClass == .narrow ? 5 : 7) {
            LiquidGlassModeSelector(
                modules: modules,
                selected: selected,
                shelfItemCount: model.shelf.items.count,
                title: navigationTitle,
                select: { model.send(.openExpanded($0)) }
            )

            Spacer(minLength: model.currentDisplayHasPhysicalNotch ? model.currentNotchWidth + 8 : 6)
            dockTools(expanded: expanded)
        }
        .frame(height: 28)
        .padding(.horizontal, 2)
    }

    private func dockTools(expanded: Bool) -> some View {
        GlassEffectContainer(spacing: 4) {
            HStack(spacing: 4) {
                if expanded {
                    Button { showingActivityCenter.toggle() } label: {
                        NooksiSymbol(
                            name: activities.active.isEmpty ? "plus" : "waveform.path.ecg",
                            role: .tertiary,
                            compact: true
                        )
                            .overlay(alignment: .topTrailing) {
                                if activities.active.count > 1 {
                                    Text("\(min(activities.active.count, 9))")
                                        .font(.system(size: 7, weight: .bold, design: .rounded))
                                        .foregroundStyle(.black)
                                        .frame(width: 11, height: 11)
                                        .background(.white, in: Circle())
                                        .offset(x: 6, y: -5)
                                }
                            }
                    }
                    .buttonStyle(NooksiGlassIconButtonStyle(role: .tertiary, compact: true))
                    .popover(isPresented: $showingActivityCenter, arrowEdge: .top) {
                        ActivityCenterPopover(model: model)
                    }
                    .onChange(of: showingActivityCenter) { _, isPresented in
                        model.send(.auxiliarySurfaceChanged(isPresented))
                    }
                    .help("Timer und Live Activities")
                    .accessibilityLabel("Timer und Live Activities")

                    if model.settings.audio.showOutputPicker {
                        Menu {
                            ForEach(model.audioOutputDevices) { device in
                                Button {
                                    model.selectAudioOutput(device.id)
                                } label: {
                                    if device.id == model.systemAudio.deviceID {
                                        Label(device.name, systemImage: "checkmark")
                                    } else {
                                        Text(device.name)
                                    }
                                }
                            }
                        } label: {
                            NooksiSymbol(
                                name: model.systemAudio.transport.symbol,
                                role: .tertiary,
                                compact: true
                            )
                            .nooksiGlassIconSurface(role: .tertiary, compact: true)
                        }
                        .menuStyle(.borderlessButton)
                        .help("Audioausgabe: \(model.systemAudio.deviceName)")
                        .accessibilityLabel("Audioausgabe")
                    }
                }

                SettingsLink {
                    NooksiSymbol(name: "gearshape", role: .tertiary, compact: true)
                }
                .buttonStyle(NooksiGlassIconButtonStyle(role: .tertiary, compact: true))
                .help("Einstellungen")

                if expanded, model.settings.pinEnabled {
                    Button { model.send(.pinToggled) } label: {
                        NooksiSymbol(
                            name: model.isPinned ? "pin.fill" : "pin",
                            role: .tertiary,
                            compact: true
                        )
                    }
                    .buttonStyle(NooksiGlassIconButtonStyle(role: .tertiary, compact: true))
                    .help(model.isPinned ? "Nicht mehr anheften" : "Anheften")
                }

                if expanded, model.isPinned {
                    Button { model.send(.dismiss) } label: {
                        NooksiSymbol(name: "xmark", role: .tertiary, compact: true)
                    }
                    .buttonStyle(NooksiGlassIconButtonStyle(role: .tertiary, compact: true))
                    .help("Schließen")
                }
            }
        }
    }

    private var navigationModules: [NotchModule] {
        model.settings.modules.compactMap { configuration in
            guard configuration.isEnabled else { return nil }
            switch configuration.id {
            case .media: return .media
            case .files: return .shelf
            case .screenshots: return .screenshots
            case .agenda: return .agenda
            }
        }
    }
    private func navigationTitle(_ module: NotchModule) -> String {
        switch module {
        case .media: "Medien"
        case .shelf: "Ablage"
        case .screenshots: "Capture"
        case .agenda: "Agenda"
        }
    }
    @ViewBuilder
    private func moduleContent(_ module: NotchModule, expanded: Bool, layout: NotchLayoutMetrics) -> some View {
        switch module {
        case .media:
            MediaView(model: model, expanded: expanded, namespace: mediaNamespace, layout: layout)
        case .shelf:
            ShelfView(model: model, expanded: expanded)
        case .screenshots:
            ScreenshotModuleView(model: model, expanded: expanded)
        case .agenda:
            AgendaView(model: model, expanded: expanded)
        }
    }

}

private struct LiquidGlassModeSelector: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Namespace private var glassNamespace
    @FocusState private var hasKeyboardFocus: Bool

    let modules: [NotchModule]
    let selected: NotchModule
    let shelfItemCount: Int
    let title: (NotchModule) -> String
    let select: (NotchModule) -> Void

    @State private var dragLocation: CGFloat?
    @State private var preview: NotchModule?

    private let itemWidth: CGFloat = 28
    private let itemHeight: CGFloat = 24
    private let itemSpacing: CGFloat = 3
    private let horizontalInset: CGFloat = 4
    private let selectorHeight: CGFloat = 28
    private static let coordinateSpaceName = "nooksi.liquid-glass-mode-selector"

    private var items: [NotchModule] { modules.isEmpty ? [.media] : modules }
    private var selectorWidth: CGFloat {
        CGFloat(items.count) * itemWidth
            + CGFloat(max(0, items.count - 1)) * itemSpacing
            + horizontalInset * 2
    }
    private var activeModule: NotchModule { preview ?? selected }
    private var activeIndex: Int { items.firstIndex(of: activeModule) ?? 0 }
    private var selectedIndex: Int { items.firstIndex(of: selected) ?? 0 }
    private var itemStride: CGFloat { itemWidth + itemSpacing }
    private var restingCenter: CGFloat {
        horizontalInset + itemWidth / 2 + CGFloat(activeIndex) * itemStride
    }
    private var lensCenter: CGFloat { dragLocation ?? restingCenter }
    private var stretch: CGFloat {
        guard let dragLocation else { return 0 }
        let origin = horizontalInset + itemWidth / 2 + CGFloat(selectedIndex) * itemStride
        return min(0.32, abs(dragLocation - origin) / max(itemStride, 1) * 0.13 + 0.06)
    }

    var body: some View {
        ZStack(alignment: .leading) {
            // Keep every refracting surface in its own render subtree. A
            // zIndex alone does not stop Liquid Glass from sampling sibling
            // content inside the same GlassEffectContainer, which made the
            // small SF Symbols appear blurred into the lens.
            GlassEffectContainer(spacing: itemSpacing) {
                ZStack(alignment: .leading) {
                    selectorBase

                    if dragLocation != nil {
                        activeLens
                            .scaleEffect(x: 1 + stretch, y: 1 - stretch * 0.12)
                            .position(x: lensCenter, y: selectorHeight / 2)
                    } else {
                        HStack(spacing: itemSpacing) {
                            ForEach(items, id: \.rawValue) { module in
                                ZStack {
                                    if module == selected { activeLens }
                                }
                                .frame(width: itemWidth, height: itemHeight)
                            }
                        }
                        .padding(.horizontal, horizontalInset)
                    }
                }
                .frame(width: selectorWidth, height: selectorHeight)
            }
            .allowsHitTesting(false)
            .zIndex(0)

            // Symbols are deliberately outside GlassEffectContainer so they
            // are composited after refraction and remain pixel-sharp.
            HStack(spacing: itemSpacing) {
                ForEach(items, id: \.rawValue) { module in
                    selectorItem(module)
                }
            }
            .padding(.horizontal, horizontalInset)
            .zIndex(10)
        }
        .frame(width: selectorWidth, height: selectorHeight)
        .fixedSize()
        .contentShape(Capsule())
        .coordinateSpace(name: Self.coordinateSpaceName)
        .highPriorityGesture(modeDragGesture)
        .focusable()
        .focused($hasKeyboardFocus)
        .onMoveCommand { direction in
            switch direction {
            case .left: selectAdjacent(step: -1)
            case .right: selectAdjacent(step: 1)
            default: break
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Bereichsauswahl")
        .accessibilityValue(title(selected))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: selectAdjacent(step: 1)
            case .decrement: selectAdjacent(step: -1)
            @unknown default: break
            }
        }
    }

    @ViewBuilder
    private var selectorBase: some View {
        if reduceTransparency {
            Capsule()
                .fill(Color(nsColor: .windowBackgroundColor).opacity(contrast == .increased ? 1 : 0.96))
        } else {
            Color.clear
                .glassEffect(
                    NooksiControlTokens.surfaceGlass(contrast: contrast, strength: 0.06),
                    in: Capsule()
                )
                .glassEffectID("mode.selector.shell", in: glassNamespace)
                .glassEffectTransition(.matchedGeometry)
        }
    }

    @ViewBuilder
    private var activeLens: some View {
        if reduceTransparency {
            Capsule()
                .fill(Color.white.opacity(contrast == .increased ? 0.24 : 0.16))
                .frame(width: itemWidth, height: itemHeight)
        } else {
            Color.clear
                .frame(width: itemWidth, height: itemHeight)
                .glassEffect(
                    NooksiControlTokens.controlGlass(for: .navigation, contrast: contrast),
                    in: Capsule()
                )
                .glassEffectID("mode.selector.lens", in: glassNamespace)
                .glassEffectTransition(.matchedGeometry)
        }
    }

    private func selectorItem(_ module: NotchModule) -> some View {
        let isActive = module == activeModule
        return Button {
            select(module)
        } label: {
            ModuleGlyph(module: module, isActive: isActive)
                .overlay(alignment: .topTrailing) {
                    if module == .shelf, shelfItemCount > 0 {
                        Text("\(min(shelfItemCount, 99))")
                            .font(.system(size: 7, weight: .bold, design: .rounded))
                            .foregroundStyle(.black)
                            .frame(minWidth: 11, minHeight: 11)
                            .background(.white, in: Capsule())
                            .offset(x: 5, y: -4)
                    }
                }
            .frame(width: itemWidth, height: itemHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(title(module))
        .accessibilityLabel(title(module))
        .accessibilityAddTraits(module == selected ? .isSelected : [])
    }

    private var modeDragGesture: some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .named(Self.coordinateSpaceName))
            .onChanged { value in
                let minimum = horizontalInset + itemWidth / 2
                let maximum = selectorWidth - horizontalInset - itemWidth / 2
                let origin = horizontalInset + itemWidth / 2 + CGFloat(selectedIndex) * itemStride
                let clamped = min(max(origin + value.translation.width, minimum), maximum)
                dragLocation = clamped
                preview = items[nearestIndex(to: clamped)]
            }
            .onEnded { _ in
                let destination = preview ?? selected
                withAnimation(reduceMotion ? nil : NooksiMotion.container) {
                    select(destination)
                    dragLocation = nil
                    preview = nil
                }
            }
    }

    private func nearestIndex(to location: CGFloat) -> Int {
        let rawIndex = ((location - horizontalInset - itemWidth / 2) / itemStride).rounded()
        return min(max(Int(rawIndex), 0), items.count - 1)
    }

    private func selectAdjacent(step: Int) {
        let currentIndex = items.firstIndex(of: selected) ?? 0
        let destination = min(max(currentIndex + step, 0), items.count - 1)
        guard destination != currentIndex else { return }
        withAnimation(reduceMotion ? nil : NooksiMotion.container) {
            select(items[destination])
        }
    }
}

private struct MediaArtworkBackground: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let data: Data
    let revision: String
    let intensity: Double
    let glow: Double

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                Color.black

                if let image = NSImage(data: data) {
                    Image(nsImage: image)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFill()
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .scaleEffect(1.055)
                        .blur(radius: 7 + min(max(intensity, 0), 0.18) * 14)
                        .saturation(0.92)
                        .opacity(0.88)

                    Image(nsImage: image)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFill()
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .saturation(0.96 + min(max(glow, 0), 0.4) * 0.18)
                        .contrast(1.03)
                        .opacity(0.94)
                }

                LinearGradient(
                    stops: [
                        .init(color: .black, location: 0),
                        .init(color: .black, location: 0.045),
                        .init(color: .black.opacity(0.52), location: 0.09),
                        .init(color: .clear, location: 0.17)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )

                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0.48),
                        .init(color: .black.opacity(0.08), location: 0.72),
                        .init(color: .black.opacity(0.28), location: 1)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .id(revision)
            .transition(.opacity)
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipped()
        }
        .animation(reduceMotion ? nil : NooksiMotion.crossfade, value: revision)
        .allowsHitTesting(false)
    }
}

private struct AmbientNotchContentView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let content: AmbientNotchContent
    let width: CGFloat
    let height: CGFloat
    let shape: ArtificialShape
    let shoulderWidth: CGFloat
    let title: (NotchModule) -> String
    let openModule: (NotchModule) -> Void
    let toggleMediaPlayback: () -> Void
    let nextMedia: () -> Void
    let nextHoverChanged: (Bool) -> Void

    private var showsText: Bool { width >= 205 && height >= 26 }
    private var showsSubtitle: Bool { width >= 300 && height >= 36 }
    private var showsNext: Bool { width >= 175 && height >= 24 }
    private var safeHorizontalInset: CGFloat {
        switch shape {
        case .notch: min(max(shoulderWidth + 8, 24), width * 0.24)
        case .island, .pill: width < 180 ? 16 : 22
        }
    }

    var body: some View {
        Group {
            switch content {
            case .media(let media):
                mediaView(media)
            case .agenda(let event):
                agendaView(event)
            case .shortcuts(let modules):
                shortcutsView(modules)
            }
        }
        // The classic shape loses `shoulderWidth` points on each lower edge.
        // Its controls therefore need a shape-aware inset, not generic panel
        // padding, to remain visibly inside the black silhouette.
        .padding(.horizontal, safeHorizontalInset)
        // `width` and `height` describe the black shape, not the larger idle
        // panel/hotspot. This is the coordinate space all ambient layout must
        // use so text can never drift outside the notch.
        .frame(width: width, height: height)
        .foregroundStyle(PremiumDesignTokens.text)
        .clipped()
        .accessibilityElement(children: .contain)
    }

    private func mediaView(_ media: MediaSnapshot) -> some View {
        ZStack {
            HStack(spacing: 0) {
                NooksiSymbol(
                    name: media.isPlaying ? "waveform" : "play.fill",
                    role: .navigation
                )
                    .frame(width: 22, height: 22)

                if showsNext {
                    Color.clear.frame(width: 26, height: 22)
                }

                Spacer(minLength: 0)

                if showsNext {
                    HStack(spacing: 4) {
                        Button(action: toggleMediaPlayback) {
                            NooksiSymbol(
                                name: media.isPlaying ? "pause.fill" : "play.fill",
                                role: .primary,
                                compact: true
                            )
                        }
                        .buttonStyle(NooksiGlassIconButtonStyle(role: .tertiary, compact: true))
                        .help(media.isPlaying ? "Pause" : "Wiedergabe")
                        .accessibilityLabel(media.isPlaying ? "Pause" : "Wiedergabe")

                        Button(action: nextMedia) {
                            NooksiSymbol(name: "forward.end.fill", role: .tertiary, compact: true)
                        }
                        .buttonStyle(NooksiGlassIconButtonStyle(role: .tertiary, compact: true))
                        .help("Nächster Titel")
                        .accessibilityLabel("Nächster Titel")
                    }
                    .onHover(perform: nextHoverChanged)
                }
            }

            if showsText {
                VStack(alignment: .center, spacing: 0) {
                    Text(media.title)
                        .font(NooksiTypography.font(size: 11, weight: .bold))
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .contentTransition(.opacity)
                        .animation(reduceMotion ? nil : NooksiMotion.content, value: media.playbackIdentifier)
                    if showsSubtitle {
                        Text([media.artist, media.source].filter { !$0.isEmpty }.joined(separator: " · "))
                            .font(NooksiTypography.content(size: 10))
                            .foregroundStyle(PremiumDesignTokens.secondary)
                            .lineLimit(1)
                            .contentTransition(.opacity)
                            .animation(reduceMotion ? nil : NooksiMotion.content, value: media.playbackIdentifier)
                    }
                }
                // Equal space on both sides keeps the title geometrically
                // centered even though only the right side has an action.
                .padding(.horizontal, showsNext ? 54 : 28)
                .frame(maxWidth: .infinity, alignment: .center)
                .allowsHitTesting(false)
            }
        }
    }

    private func agendaView(_ event: CalendarEventSnapshot) -> some View {
        ZStack {
            HStack(spacing: 0) {
                Circle()
                    .fill(calendarColor(event.color))
                    .frame(width: 7, height: 7)
                    .frame(width: 24, height: 24)
                Spacer(minLength: 0)
                Color.clear.frame(width: 24, height: 24)
            }

            if showsText {
                VStack(alignment: .center, spacing: 0) {
                    Text(event.title)
                        .font(NooksiTypography.content(size: 11, weight: .semibold))
                        .lineLimit(1)
                        .truncationMode(.tail)
                    if showsSubtitle {
                        Text(event.start.formatted(date: .omitted, time: .shortened))
                            .font(NooksiTypography.font(size: 10))
                            .foregroundStyle(PremiumDesignTokens.secondary)
                            .lineLimit(1)
                    }
                }
                .padding(.horizontal, 34)
                .frame(maxWidth: .infinity, alignment: .center)
            } else {
                Image(systemName: "calendar")
                    .font(NooksiTypography.font(size: 12, weight: .bold))
            }
        }
    }

    private func shortcutsView(_ modules: [NotchModule]) -> some View {
        HStack(spacing: width < 190 ? 5 : 8) {
            ForEach(modules, id: \.rawValue) { module in
                Button { openModule(module) } label: {
                    ModuleGlyph(module: module)
                        .frame(width: height < 22 ? 15 : 18, height: height < 22 ? 15 : 18)
                }
                .buttonStyle(NooksiGlassIconButtonStyle(role: .tertiary, compact: true))
                .help(title(module))
                .accessibilityLabel(title(module))
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func calendarColor(_ rgb: [Double]) -> Color {
        rgb.count >= 3 ? Color(red: rgb[0], green: rgb[1], blue: rgb[2]) : PremiumDesignTokens.interactive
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

private struct ActivityGlanceView: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var center: ActivityCenter
    @State private var now = Date()

    private let ticker = Timer.publish(every: 1, on: .main, in: .common).autoconnect()
    let fallback: ActivityDescriptor

    init(model: AppModel, fallback: ActivityDescriptor) {
        self.model = model
        self.fallback = fallback
        _center = ObservedObject(wrappedValue: model.activities)
    }

    var body: some View {
        let activity = center.isManualSelection ? (center.selectedActivity ?? fallback) : (center.active.first(where: { $0.id == fallback.id }) ?? fallback)
        HStack(spacing: 11) {
            artworkOrIcon(activity)
                .frame(width: 42, height: 42)
                .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))

            VStack(alignment: .leading, spacing: 4) {
                Text(activity.title)
                    .font(NooksiTypography.content(size: 14, weight: .semibold))
                    .lineLimit(1)
                Text(subtitle(activity, at: now))
                    .font(NooksiTypography.content(size: 10.5, weight: .medium))
                    .foregroundStyle(.white.opacity(PremiumDesignTokens.secondaryTextOpacity))
                    .lineLimit(1)
                if let progress = activity.displayedProgress(at: now) {
                    ProgressView(value: progress)
                        .progressViewStyle(.linear)
                        .tint(tint(activity.kind))
                        .frame(maxWidth: 150)
                }
            }

            Spacer(minLength: 6)
            if activity.kind == .timer {
                timerControls(activity)
            }
            if activity.kind == .calendar {
                VStack(spacing: 4) {
                    if activity.actions.contains(.joinMeeting) {
                        Button("Beitreten") { model.performActivityAction(.joinMeeting, activity: activity) }
                    }
                    Button("Agenda") { model.send(.openExpanded(.agenda)) }
                }.buttonStyle(PremiumPressButtonStyle())
            }
            if center.active.count > 1 {
                VStack(spacing: 5) {
                    Button { center.selectPrevious() } label: { Image(systemName: "chevron.left") }
                    Button { center.selectNext() } label: { Image(systemName: "chevron.right") }
                }
                .buttonStyle(.plain)
                .font(NooksiTypography.font(size: 8, weight: .bold))
                .foregroundStyle(.white.opacity(0.5))
            }
        }
        .foregroundStyle(.white)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 18).onEnded { value in
            if value.translation.width < -24 { center.selectNext() }
            else if value.translation.width > 24 { center.selectPrevious() }
        })
        .focusable()
        .onKeyPress(.leftArrow) { center.selectPrevious(); return .handled }
        .onKeyPress(.rightArrow) { center.selectNext(); return .handled }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(activity.title)
        .onReceive(ticker) { date in
            guard activity.kind == .timer, activity.status == .active else { return }
            now = date
        }
    }

    @ViewBuilder private func artworkOrIcon(_ activity: ActivityDescriptor) -> some View {
        if activity.kind == .media, let data = model.media.artworkData, let image = NSImage(data: data) {
            Image(nsImage: image).resizable().scaledToFill()
        } else {
            ZStack {
                tint(activity.kind).opacity(0.17)
                Image(systemName: activity.symbol)
                    .font(NooksiTypography.font(size: 18, weight: .semibold))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(tint(activity.kind))
            }
        }
    }

    private func subtitle(_ activity: ActivityDescriptor, at date: Date) -> String {
        if let timer = activity.timer {
            if activity.status == .completed { return activity.subtitle }
            return activity.status == .paused
                ? "Pausiert · \(MediaTimeFormatter.string(timer.remaining(at: date)))"
                : MediaTimeFormatter.string(timer.remaining(at: date))
        }
        return activity.subtitle
    }

    private func timerControls(_ activity: ActivityDescriptor) -> some View {
        HStack(spacing: 5) {
            if activity.status != .completed {
                Button { model.toggleTimer(activity.id) } label: {
                    Image(systemName: activity.status == .paused ? "play.fill" : "pause.fill")
                        .frame(width: 25, height: 25)
                        .background(.white.opacity(0.1), in: Circle())
                }
                Button { model.cancelTimer(activity.id) } label: {
                    Image(systemName: "xmark")
                        .frame(width: 25, height: 25)
                }
            } else {
                Button { model.restartTimer(activity.id) } label: {
                    Image(systemName: "arrow.clockwise")
                        .frame(width: 25, height: 25)
                        .background(.white.opacity(0.1), in: Circle())
                }
            }
        }
        .buttonStyle(PremiumPressButtonStyle())
        .font(NooksiTypography.font(size: 9, weight: .bold))
    }

    private func tint(_ kind: ActivityKind) -> Color {
        switch kind {
        case .calendar: PremiumDesignTokens.interactive
        case .timer: PremiumDesignTokens.interactive
        case .screenshot: PremiumDesignTokens.interactive
        case .shelf: PremiumDesignTokens.interactive
        case .battery: .green
        case .audioDevice: PremiumDesignTokens.interactive
        case .error: .red
        case .media: PremiumDesignTokens.interactive
        case .system: .white
        }
    }
}

private struct ActivityCenterPopover: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var center: ActivityCenter
    @State private var customMinutes = 10.0
    @State private var historyExpanded = false
    @State private var now = Date()

    private let ticker = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    init(model: AppModel) {
        self.model = model
        _center = ObservedObject(wrappedValue: model.activities)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Live Activities")
                            .font(NooksiTypography.font(size: 16, weight: .semibold, design: .rounded))
                        Text("Timer starten oder laufende Vorgänge steuern")
                            .font(NooksiTypography.font(.caption))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "waveform.path.ecg")
                        .foregroundStyle(PremiumDesignTokens.interactive)
                }

                VStack(alignment: .leading, spacing: 9) {
                    Text("NEUER TIMER")
                        .font(NooksiTypography.font(size: 9, weight: .bold))
                        .foregroundStyle(.secondary)
                    HStack(spacing: 7) {
                        timerPreset(5)
                        timerPreset(15)
                        timerPreset(25)
                    }
                    HStack {
                        Stepper(value: $customMinutes, in: 1...240, step: 1) {
                            Text("\(Int(customMinutes)) Minuten")
                                .monospacedDigit()
                        }
                        Spacer()
                        Button("Starten") { _ = model.startTimer(minutes: customMinutes) }
                            .buttonStyle(PrimaryButtonStyle())
                    }
                }

                if center.active.isEmpty {
                    Label("Keine laufenden Aktivitäten", systemImage: "checkmark.circle")
                        .font(NooksiTypography.font(.callout))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.vertical, 12)
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("AKTIV")
                            .font(NooksiTypography.font(size: 9, weight: .bold))
                            .foregroundStyle(.secondary)
                        ForEach(center.active) { activity in
                            activityRow(activity)
                        }
                    }
                }

                if !center.history.isEmpty {
                    DisclosureGroup("Letzte Aktivitäten", isExpanded: $historyExpanded) {
                        VStack(spacing: 6) {
                            ForEach(center.history) { activity in
                                HStack(spacing: 8) {
                                    Button { model.reopenHistoricalActivity(activity) } label: {
                                        HStack(spacing: 8) {
                                            Image(systemName: activity.symbol).frame(width: 18)
                                            VStack(alignment: .leading, spacing: 1) {
                                                Text(activity.title).lineLimit(1)
                                                Text(activity.updatedAt, style: .relative)
                                                    .font(NooksiTypography.font(.caption2)).foregroundStyle(.secondary)
                                            }
                                        }
                                    }
                                    .buttonStyle(.plain)
                                    Spacer()
                                    Button { center.removeHistory(id: activity.id) } label: {
                                        Image(systemName: "xmark")
                                    }.buttonStyle(.plain)
                                }
                            }
                            Button("Verlauf löschen", role: .destructive) { center.clearHistory() }
                                .font(NooksiTypography.font(.caption))
                                .frame(maxWidth: .infinity, alignment: .trailing)
                        }
                        .padding(.top, 8)
                    }
                }
            }
            .padding(18)
        }
        .frame(width: 350, height: min(520, 245 + CGFloat(center.active.count + center.history.count) * 38))
        .onReceive(ticker) { date in
            guard center.active.contains(where: { $0.kind == .timer && $0.status == .active }) else { return }
            now = date
        }
    }

    private func timerPreset(_ minutes: Double) -> some View {
        Button("\(Int(minutes)) min") { _ = model.startTimer(minutes: minutes) }
            .buttonStyle(PremiumPressButtonStyle())
            .frame(maxWidth: .infinity)
    }

    private func activityRow(_ activity: ActivityDescriptor) -> some View {
        HStack(spacing: 10) {
            Image(systemName: activity.symbol)
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(activity.kind == .error ? .red : PremiumDesignTokens.interactive)
                .frame(width: 24, height: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(activity.title).font(NooksiTypography.font(.callout).weight(.medium)).lineLimit(1)
                if let timer = activity.timer {
                    Text(activity.status == .paused ? "Pausiert · \(MediaTimeFormatter.string(timer.remaining(at: now)))" : MediaTimeFormatter.string(timer.remaining(at: now)))
                        .font(NooksiTypography.font(.caption)).foregroundStyle(.secondary).monospacedDigit()
                } else if !activity.subtitle.isEmpty {
                    Text(activity.subtitle).font(NooksiTypography.font(.caption)).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer()
            if activity.kind == .calendar {
                if activity.actions.contains(.joinMeeting) {
                    Button("Beitreten") { model.performActivityAction(.joinMeeting, activity: activity) }.buttonStyle(.plain)
                }
                Button { model.performActivityAction(.openCalendar, activity: activity) } label: { Image(systemName: "arrow.up.forward.square") }.buttonStyle(.plain).help("Kalender öffnen")
                Button { center.remove(id: activity.id) } label: { Image(systemName: "xmark") }.buttonStyle(.plain)
            } else if activity.kind == .timer, activity.status != .completed {
                Button { model.toggleTimer(activity.id) } label: {
                    Image(systemName: activity.status == .paused ? "play.fill" : "pause.fill")
                }.buttonStyle(.plain)
                Button { model.cancelTimer(activity.id) } label: { Image(systemName: "xmark") }
                    .buttonStyle(.plain)
            } else {
                Button { center.remove(id: activity.id, addToHistory: activity.isHistoryEligible) } label: { Image(systemName: "xmark") }
                    .buttonStyle(.plain)
            }
        }
        .padding(9)
        .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
    }
}
