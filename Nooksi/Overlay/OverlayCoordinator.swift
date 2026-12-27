import AppKit
import Combine
import SwiftUI

/// Places the constant-size panel on the right display and connects pointer,
/// keyboard and menu events with the model. It never animates the window.
@MainActor
final class OverlayCoordinator {
    private let panel = NotchPanel()
    private let model: AppModel
    private let tracker: PointerTracker
    private let spacer = MenuBarSpacer()
    private let fullScreen = FullScreenObserver()
    private let menus = AppMenuObserver()
    private var cancellables: Set<AnyCancellable> = []
    private var keyMonitor: Any?
    private var profile: DisplayProfile?

    init(model: AppModel) {
        self.model = model
        tracker = PointerTracker(panel: panel)
        let host = NotchHostingView(rootView: AnyView(NotchRootView(model: model)))
        host.filesDropped = { [weak model] urls in model?.addFiles(urls) }
        host.volumeScrolled = { [weak model] step in model?.adjustVolume(by: step) ?? false }
        panel.contentView = host

        tracker.region = { [weak self] in self?.pointerRegion }
        tracker.acceptsPointer = { [weak self] in self?.acceptsPointer ?? true }
        tracker.insideChanged = { [weak model] inside in model?.send(.hoverChanged(inside)) }
        tracker.controlsChanged = { [weak model] on in model?.setPointerOnControls(on) }
        tracker.fileDragChanged = { [weak model] near in model?.send(.dragChanged(near)) }
        tracker.pressChanged = { [weak model] pressing in model?.send(.interactionChanged(pressing)) }
        tracker.clickedOutside = { [weak self] in
            // Ending text input first releases its hold on the island.
            if self?.panel.isKeyWindow == true { self?.panel.makeFirstResponder(nil) }
            DispatchQueue.main.async { self?.model.send(.outsideClicked) }
        }

        // `$state` fires before the value is stored, so wait one turn.
        model.$state.removeDuplicates().dropFirst().receive(on: DispatchQueue.main).sink { [weak self] state in
            guard let self else { return }
            if state != .idle, self.model.settings.openOnActiveDisplay || self.model.settings.displayTarget == .pointer {
                self.place()
            }
            if state == .idle, self.panel.isKeyWindow { self.panel.resignKey() }
            self.tracker.synchronize()
        }.store(in: &cancellables)
        model.settings.objectWillChange.receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.place() }.store(in: &cancellables)
        // A timer can widen the right side of a housing.
        model.$currentTimer.map { $0 != nil }.removeDuplicates().dropFirst().receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.spacer.update(after: 0.6) }.store(in: &cancellables)
        model.$isOverlayHiddenForCapture.removeDuplicates().dropFirst().receive(on: DispatchQueue.main).sink { [weak self] hidden in
            if hidden { self?.panel.orderOut(nil) } else { self?.panel.orderFrontRegardless() }
        }.store(in: &cancellables)

        let center = NotificationCenter.default
        center.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .receive(on: DispatchQueue.main).sink { [weak self] _ in self?.place() }.store(in: &cancellables)
        // Menus run their own event loop; keep the island open underneath them.
        center.publisher(for: NSMenu.didBeginTrackingNotification)
            .sink { [weak model] _ in MainActor.assumeIsolated { model?.send(.auxiliarySurfaceChanged(true)) } }.store(in: &cancellables)
        center.publisher(for: NSMenu.didEndTrackingNotification).receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.model.send(.auxiliarySurfaceChanged(false))
                self?.tracker.synchronize()
            }.store(in: &cancellables)

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard event.keyCode == 53, let self, event.window === self.panel,
                  case .expanded = self.model.state else { return event }
            self.model.send(.dismiss)
            return nil
        }
    }

    func show() {
        place()
        fullScreen.screen = { [weak self] in self?.profile?.screen }
        fullScreen.changed = { [weak self] in
            guard let self else { return }
            self.model.setFullScreen(self.fullScreen.isFullScreen)
            self.updateMenus()
            self.tracker.synchronize()
        }
        fullScreen.start()
        // Menus slide away during a film; the island must not move there.
        menus.isEnabled = { [weak model] in model?.settings.islandAvoidsMenus == true && model?.currentDisplayHasPhysicalNotch == false }
        menus.changed = { [weak self] in self?.updateMenus() }
        menus.start()
        panel.orderFrontRegardless()
        tracker.start()
        tracker.synchronize()
        spacer.island = { [weak self] in self?.idleIslandExtent }
        spacer.start()
    }

    func stop() {
        tracker.stop()
        spacer.stop()
        fullScreen.stop()
        menus.stop()
    }

    private func updateMenus() {
        guard !model.isFullScreen else { return }
        model.updateMenus(end: menus.menusEnd, isTrusted: menus.isTrusted)
        tracker.synchronize()
    }

    /// Over a film the pointer does nothing: the island only opens on purpose,
    /// by the shortcut or by dragging a file to it.
    private var acceptsPointer: Bool {
        if case .expanded = model.state { return true }
        return !model.isFullScreen
    }

    /// The closed island including its growth under the pointer.
    private var idleIslandExtent: (screen: NSScreen, extent: ClosedRange<CGFloat>)? {
        guard let profile, model.settings.menuBarAvoidsIsland, !profile.hasPhysicalNotch,
              model.currentDisplayHasPhysicalNotch || model.settings.displaySettings.artificialNotchVisible, model.currentNotchSize.height > 5 else { return nil }
        let center = profile.screen.frame.midX
        if model.currentDisplayHasPhysicalNotch {
            // A housing chosen by hand. The chosen sides count even while they
            // are empty, so the menu bar does not move with every pause.
            let sides = model.settings.displaySettings.notchAccessories
            let halfWidth = model.currentNotchSize.width / 2 + NotchGeometry.housingShoulder + 2
            let trailing = model.currentTimer == nil ? sides.trailing.width : max(sides.trailing.width, NotchAccessory.timer.width)
            return (profile.screen, (center - halfWidth - sides.leading.width)...(center + halfWidth + trailing))
        }
        let halfWidth = (model.currentNotchSize.width + NotchGeometry.hoverGrowth.width) / 2 + 2
        return (profile.screen, (center - halfWidth)...(center + halfWidth))
    }

    private var pointerRegion: PointerRegion? {
        guard let profile, panel.isVisible else { return nil }
        let settings = model.settings.displaySettings
        let geometry = model.geometry
        return PointerRegion(
            topCenter: CGPoint(x: profile.screen.frame.midX + geometry.centerOffset, y: profile.screen.frame.maxY),
            size: geometry.size,
            shoulderWidth: geometry.shoulder
                ?? (settings.artificialShape == .notch || model.currentDisplayHasPhysicalNotch ? settings.shoulderWidth : 0),
            minimumHeight: geometry.size.height < settings.activationHeight ? settings.activationHeight : 0,
            controlsWidth: model.idleControlsWidth,
            leadingControlsWidth: model.idleLeadingControlsWidth
        )
    }

    private func place() {
        guard let screen = targetScreen() else { return }
        let profile = DisplayProfile.make(screen: screen)
        self.profile = profile
        model.settings.selectDisplay(id: profile.id)
        let settings = model.settings.displaySettings
        let usesPhysicalLayout = profile.usesPhysicalLayout(settings: settings)
        model.updateDisplay(
            hasPhysicalNotch: usesPhysicalLayout,
            notchSize: profile.notchSize(settings: settings),
            screenSize: screen.frame.size,
            scale: screen.backingScaleFactor
        )
        let size = NotchGeometry.panelSize(
            hasPhysicalNotch: usesPhysicalLayout,
            notchSize: profile.notchSize(settings: settings),
            settings: settings,
            screenSize: screen.frame.size
        )
        let frame = NSRect(
            x: (screen.frame.midX - size.width / 2).rounded(),
            y: screen.frame.maxY - size.height,
            width: size.width, height: size.height
        )
        if panel.frame != frame { panel.setFrame(frame, display: true) }
        // Dragging the width slider must not move the menu bar at every step.
        spacer.update(after: 0.6)
        fullScreen.update()
        menus.update()
        updateMenus()
        tracker.synchronize()
    }

    private func targetScreen() -> NSScreen? {
        let screens = NSScreen.screens
        let underPointer = screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) }
        if model.settings.openOnActiveDisplay, model.state != .idle { return underPointer ?? screens.first }
        switch model.settings.displayTarget {
        case .main: return screens.first
        case .builtIn:
            return screens.first {
                ($0.deviceDescription[.init("NSScreenNumber")] as? CGDirectDisplayID).map { CGDisplayIsBuiltin($0) != 0 } ?? false
            } ?? screens.first
        case .pointer: return underPointer ?? screens.first
        case .automatic: return screens.first { DisplayProfile.make(screen: $0).hasPhysicalNotch } ?? screens.first
        }
    }
}
