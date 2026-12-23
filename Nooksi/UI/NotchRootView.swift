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
            shoulderWidth: CGFloat(display.shoulderWidth),
            shoulderDepth: CGFloat(display.shoulderDepth),
            style: model.currentDisplayHasPhysicalNotch ? .notch : display.artificialShape
        )
        ZStack(alignment: .top) {
            // The surface itself opens the island. It sits below the content,
            // so a button press never counts as a click on the surface too.
            Color.black
                .contentShape(Rectangle())
                .onTapGesture(perform: surfaceTapped)
            coverGlow
            content
                .frame(width: geometry.size.width, height: geometry.size.height, alignment: .top)
        }
        .frame(width: geometry.size.width, height: geometry.size.height, alignment: .top)
        .clipShape(shape)
        .overlay {
            if contrast == .increased, !isIdle { shape.stroke(Color.white.opacity(0.55), lineWidth: 1) }
        }
        .compositingGroup()
        .shadow(color: .black.opacity(isIdle ? 0 : display.shadowStrength), radius: isIdle ? 0 : 18, y: isIdle ? 0 : 8)
        .opacity(isVisible ? 1 : 0)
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
        return !model.currentDisplayHasPhysicalNotch && display.artificialNotchVisible
    }

    @ViewBuilder private var content: some View {
        switch model.state {
        case .idle:
            IdleIslandView(model: model, artwork: artwork)
                .transition(contentTransition)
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

    /// A soft trace of the cover colour, never strong enough to affect legibility.
    private var coverGlow: some View {
        RadialGradient(
            colors: [artwork.palette.color.opacity(display.coverGlow), .clear],
            center: UnitPoint(x: 0.16, y: 0.55), startRadius: 0, endRadius: 330
        )
        .opacity(model.state == .expanded(.media) && artwork.image != nil && !reduceTransparency && contrast != .increased ? 1 : 0)
        .allowsHitTesting(false)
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
        case .screenshots: String(localized: "Capture")
        case .agenda: String(localized: "Agenda")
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
        VStack(spacing: 10) {
            IslandNavigationBar(model: model, selected: module)
                .frame(height: 28)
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
        .padding(.top, 6)
        .padding(.bottom, 14)
        .padding(.horizontal, CGFloat(model.settings.displaySettings.shoulderWidth) + 18)
    }
}

struct IslandNavigationBar: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var activities: ActivityCenter
    @State private var showsActivities = false
    let selected: NotchModule

    init(model: AppModel, selected: NotchModule) {
        self.model = model
        self.selected = selected
        _activities = ObservedObject(wrappedValue: model.activities)
    }

    var body: some View {
        HStack(spacing: 2) {
            ForEach(model.navigationModules, id: \.self) { module in
                Button { model.send(.selectModule(module)) } label: {
                    Image(systemName: module.symbol)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(module == selected ? PremiumDesignTokens.text : PremiumDesignTokens.tertiary)
                        .overlay(alignment: .topTrailing) {
                            if module == .shelf, !model.shelf.items.isEmpty {
                                Circle().fill(PremiumDesignTokens.interactive).frame(width: 5, height: 5).offset(x: 5, y: -2)
                            }
                        }
                }
                .buttonStyle(NooksiIconButtonStyle(role: .tertiary))
                .help(module.title)
                .accessibilityLabel(module.title)
                .accessibilityAddTraits(module == selected ? .isSelected : [])
            }
            Spacer(minLength: model.currentDisplayHasPhysicalNotch ? model.currentNotchSize.width : 8)
            if let timer = runningTimer { timerButton(timer) }
            if model.settings.pinEnabled {
                Button { model.send(.pinToggled) } label: {
                    Image(systemName: model.isPinned ? "pin.fill" : "pin")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(model.isPinned ? PremiumDesignTokens.text : PremiumDesignTokens.tertiary)
                }
                .buttonStyle(NooksiIconButtonStyle(role: .tertiary))
                .help(model.isPinned ? "Nicht mehr anheften" : "Offen halten")
                .accessibilityLabel(model.isPinned ? "Nicht mehr anheften" : "Offen halten")
            }
            moreMenu
        }
        .padding(.horizontal, -6)
        .popover(isPresented: $showsActivities, arrowEdge: .bottom) { ActivityCenterPopover(model: model) }
        .onChange(of: showsActivities) { _, shown in model.send(.auxiliarySurfaceChanged(shown)) }
        .onDisappear { if showsActivities { model.send(.auxiliarySurfaceChanged(false)) } }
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
                .foregroundStyle(PremiumDesignTokens.tertiary)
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
