import AppKit
import SwiftUI

/// Draws the island at the top centre of the fixed panel. Shape, size and
/// content share a single spring, so they can never drift apart.
struct NotchRootView: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var settings: AppSettingsStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.openSettings) private var openSettings
    @State private var artwork = ResolvedArtwork()

    init(model: AppModel) {
        self.model = model
        _settings = ObservedObject(wrappedValue: model.settings)
    }

    private var display: DisplaySettings { settings.displaySettings }
    private var isIdle: Bool { model.state == .idle }

    var body: some View {
        let geometry = model.geometry
        let shape = NotchShape(
            radius: geometry.cornerRadius,
            shoulderWidth: geometry.shoulder ?? CGFloat(display.shoulderWidth),
            shoulderDepth: geometry.shoulder ?? CGFloat(display.shoulderDepth),
            style: model.currentDisplayHasPhysicalNotch ? .notch : display.artificialShape
        )
        ZStack(alignment: .top) {
            // The surface itself opens the island. It sits below the content,
            // so a button press never counts as a click on the surface too.
            Color.black
                .contentShape(Rectangle())
                .onTapGesture(perform: surfaceTapped)
            livingCover
            content
                .frame(width: geometry.size.width, height: geometry.size.height, alignment: .top)
            MediaHeroView(model: model, artwork: artwork, size: geometry.size)
        }
        .frame(width: geometry.size.width, height: geometry.size.height, alignment: .top)
        // A hint of light along the edge, in one colour: gradients are costly.
        .overlay {
            shape.stroke(Color.white.opacity(0.13), lineWidth: 1.6)
            .opacity(isIdle ? 0 : 1)
            .allowsHitTesting(false)
        }
        .clipShape(shape)
        .overlay {
            if contrast == .increased, !isIdle { shape.stroke(Color.white.opacity(0.55), lineWidth: 1) }
        }
        .compositingGroup()
        .shadow(color: .black.opacity(isIdle ? 0 : display.shadowStrength), radius: isIdle ? 0 : 18, y: isIdle ? 0 : 8)
        .opacity(isVisible ? 1 : 0)
        .offset(x: geometry.centerOffset)
        .animation(animation, value: geometry)
        .animation(animation, value: model.state)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .foregroundStyle(PremiumDesignTokens.text)
        .font(NooksiTypography.content(size: 13))
        .tint(PremiumDesignTokens.interactive)
        .environment(\.colorScheme, .dark)
        .ignoresSafeArea()
        .task(id: model.media.artworkRevision) {
            let resolved = ResolvedArtwork.resolve(model.media)
            withAnimation(reduceMotion ? nil : NooksiMotion.crossfade) { artwork = resolved }
        }
        .onAppear {
            model.openSettingsAction = {
                NSApp.activate()
                openSettings()
            }
        }
    }

    private var animation: Animation {
        reduceMotion
            ? .linear(duration: 0.1)
            : NooksiMotion.island(speed: display.animationSpeed, springIntensity: display.springIntensity)
    }

    private var isVisible: Bool {
        guard isIdle else { return true }
        return model.currentDisplayHasPhysicalNotch ? !model.notchAccessories.isEmpty : display.artificialNotchVisible
    }

    @ViewBuilder private var content: some View {
        switch model.state {
        case .idle:
            if model.currentDisplayHasPhysicalNotch {
                HousingSidesView(model: model, artwork: artwork).transition(contentTransition)
            } else {
                IdleIslandView(model: model, artwork: artwork).transition(contentTransition)
            }
        case .glance(let activity):
            ActivityGlanceView(model: model, fallback: activity)
                .padding(.horizontal, CGFloat(display.shoulderWidth) + 18)
                .padding(.top, model.currentDisplayHasPhysicalNotch ? model.currentNotchSize.height : 0)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .transition(contentTransition)
        case .expanded(let module):
            ExpandedIslandView(model: model, module: module, artwork: artwork)
                .transition(contentTransition)
        }
    }

    private var contentTransition: AnyTransition {
        reduceMotion ? .opacity : .asymmetric(
            insertion: .opacity.combined(with: .scale(scale: 0.96, anchor: .top)).animation(.easeOut(duration: 0.26).delay(0.05)),
            removal: .opacity.animation(.easeOut(duration: 0.10))
        )
    }

    /// The colours of the cover, strongest while its player is open.
    @ViewBuilder private var livingCover: some View {
        if let backdrop = artwork.backdrop, !reduceTransparency, contrast != .increased, !isIdle, !model.media.title.isEmpty,
           case .expanded(let module) = model.state {
            LivingCoverBackground(backdrop: backdrop, isMoving: model.media.isPlaying && module == .media && !reduceMotion)
                .opacity(module == .media ? 1 : 0.38)
                .id(artwork.revision)
                .transition(.opacity)
        }
    }

    private func surfaceTapped() {
        guard settings.clickEnabled, !isExpanded else { return }
        if isIdle, case .agenda = IdleIslandView.content(model: model, now: Date()) {
            model.send(.openExpanded(.agenda))
        } else {
            model.send(.clicked)
        }
    }

    private var isExpanded: Bool {
        if case .expanded = model.state { return true }
        return false
    }
}

extension NotchModule {
    var title: String {
        switch self {
        case .media: String(localized: "Übersicht")
        case .shelf: String(localized: "Ablage")
        case .screenshots: String(localized: "Screenshot")
        case .agenda: String(localized: "Kalender")
        }
    }

    var symbol: String {
        switch self {
        case .media: "music.note.house.fill"
        case .shelf: "tray.full.fill"
        case .screenshots: "camera.viewfinder"
        case .agenda: "calendar"
        }
    }
}

/// The opened island: a quiet navigation row and one module below it.
struct ExpandedIslandView: View {
    @ObservedObject var model: AppModel
    let module: NotchModule
    let artwork: ResolvedArtwork

    var body: some View {
        VStack(spacing: IslandLayout.navigationSpacing) {
            IslandNavigationBar(model: model, selected: module)
                .frame(height: IslandLayout.navigationHeight)
            ZStack {
                switch module {
                case .media: MediaView(model: model, artwork: artwork)
                case .shelf: ShelfView(model: model)
                case .screenshots: ScreenshotModuleView(model: model)
                case .agenda: AgendaView(model: model)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .id(module)
            .transition(.opacity)
        }
        .padding(.top, IslandLayout.top)
        .padding(.bottom, IslandLayout.bottom)
        .padding(.horizontal, IslandLayout.horizontalPadding(shoulderWidth: model.settings.displaySettings.shoulderWidth))
    }
}

/// A small labelled switch for the pages; everything rare is in the menu.
struct IslandNavigationBar: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var activities: ActivityCenter
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var namespace
    @State private var showsActivities = false
    let selected: NotchModule

    init(model: AppModel, selected: NotchModule) {
        self.model = model
        self.selected = selected
        _activities = ObservedObject(wrappedValue: model.activities)
    }

    /// Screenshots are taken from the menu; their page only shows up while open.
    private var pages: [NotchModule] {
        model.navigationModules.filter { $0 != .screenshots || selected == .screenshots }
    }

    var body: some View {
        HStack(spacing: 6) {
            HStack(spacing: 2) {
                ForEach(pages, id: \.self) { page in tab(page) }
            }
            .animation(reduceMotion ? nil : NooksiMotion.container, value: selected)
            Spacer(minLength: model.currentDisplayHasPhysicalNotch ? model.currentNotchSize.width : 8)
            if let timer = runningTimer { timerButton(timer) }
            if model.isPinned {
                Button { model.send(.pinToggled) } label: {
                    Image(systemName: "pin.fill").font(.system(size: 12, weight: .semibold)).quietSymbol(isActive: true)
                }
                .buttonStyle(NooksiIconButtonStyle(role: .tertiary))
                .help("Nicht mehr anheften")
                .accessibilityLabel("Nicht mehr anheften")
            }
            moreMenu
        }
        .padding(.leading, -10)
        .padding(.trailing, -6)
        .popover(isPresented: $showsActivities, arrowEdge: .bottom) { ActivityCenterPopover(model: model) }
        .onChange(of: showsActivities) { _, shown in model.send(.auxiliarySurfaceChanged(shown)) }
        .onDisappear { if showsActivities { model.send(.auxiliarySurfaceChanged(false)) } }
    }

    private func tab(_ page: NotchModule) -> some View {
        Button { model.send(.selectModule(page)) } label: {
            HStack(spacing: 5) {
                // Beside a camera housing there is only room for symbols.
                if model.currentDisplayHasPhysicalNotch { Image(systemName: page.symbol) }
                else { Text(page.title) }
                if page == .shelf, !model.shelf.items.isEmpty {
                    Text("\(model.shelf.items.count)")
                        .font(NooksiTypography.font(size: 11, weight: .bold).monospacedDigit())
                        .padding(.horizontal, 5)
                        .frame(minWidth: 17, minHeight: 15)
                        .background(Color.white.opacity(0.18), in: Capsule())
                }
            }
            .font(NooksiTypography.font(size: 12, weight: .semibold))
            .foregroundStyle(.white)
            .opacity(page == selected ? 1 : 0.58)
            .padding(.horizontal, 10)
            .frame(height: IslandLayout.navigationHeight)
            .background {
                if page == selected {
                    Capsule().fill(Color.white.opacity(0.15)).matchedGeometryEffect(id: "page", in: namespace)
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(PremiumPressButtonStyle())
        .help(page.title)
        .accessibilityLabel(page.title)
        .accessibilityAddTraits(page == selected ? .isSelected : [])
    }

    private var runningTimer: ActivityDescriptor? {
        activities.active.first { $0.kind == .timer && $0.status != .completed && $0.timer != nil }
    }

    private func timerButton(_ activity: ActivityDescriptor) -> some View {
        Button { showsActivities = true } label: {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                Label(MediaTimeFormatter.string(activity.timer?.remaining(at: context.date) ?? 0), systemImage: activity.status == .paused ? "pause.fill" : "timer")
                    .monospacedDigit()
            }
        }
        .buttonStyle(NooksiPillButtonStyle())
        .help(activity.title)
    }

    private var moreMenu: some View {
        Menu {
            if model.navigationModules.contains(.screenshots) {
                Menu("Screenshot") {
                    Button("Bereich") { model.captureScreenshot(.area) }
                    Button("Fenster") { model.captureScreenshot(.window) }
                    Button("Bildschirm") { model.captureScreenshot(.display) }
                    Divider()
                    Button("Letzte Aufnahme zeigen") { model.send(.selectModule(.screenshots)) }
                }
            }
            if model.settings.pinEnabled {
                Button(model.isPinned ? "Nicht mehr anheften" : "Offen halten") { model.send(.pinToggled) }
            }
            Divider()
            Menu("Timer starten") {
                ForEach([5, 15, 25, 45], id: \.self) { minutes in
                    Button("\(minutes) Minuten") { model.startTimer(minutes: Double(minutes)) }
                }
            }
            Button("Timer und Aktivitäten …") {
                // Let the menu finish closing before the popover takes over.
                DispatchQueue.main.async { showsActivities = true }
            }
            Divider()
            Button("Einstellungen …") { model.openSettingsAction?() }
            Button("nooksi beenden") { NSApp.terminate(nil) }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 13, weight: .semibold))
                .quietSymbol()
                .frame(width: 27, height: 27)
                .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Mehr")
        .accessibilityLabel("Mehr")
    }
}
