import AppKit
import Combine
import QuartzCore
import SwiftUI

@MainActor
final class OverlayCoordinator {
    private let panel = NotchPanel()
    private let model: AppModel
    private var cancellables: Set<AnyCancellable> = []
    private var screenObserver: NSObjectProtocol?
    private var localKeyMonitor: Any?
    private var localClickMonitor: Any?
    private var outsideClickMonitor: Any?
    private var localPointerMonitor: Any?
    private var globalPointerMonitor: Any?
    private var lastState: NotchState = .idle
    private(set) var profile: DisplayProfile?

    init(model: AppModel) {
        self.model = model
        let host = DropHostingView(rootView: AnyView(NotchRootView(model: model)))
        host.hoverChanged = { [weak model] inside in
            Task { @MainActor in model?.send(.hoverChanged(inside)) }
        }
        host.dragChanged = { [weak model] active in
            Task { @MainActor in model?.send(.dragChanged(active)) }
        }
        host.filesDropped = { [weak model] urls in
            Task { @MainActor in model?.addFiles(urls) }
        }
        host.interactionChanged = { [weak model] active in
            Task { @MainActor in model?.send(.interactionChanged(active)) }
        }
        host.dismissRequested = { [weak model] in
            Task { @MainActor in
                guard let model, case .expanded = model.state else { return }
                model.send(.dismiss)
            }
        }
        panel.contentView = host
        panel.fileDropDestination = host
        model.$state.sink { [weak self] state in
            Task { @MainActor in
                guard let self else { return }
                if self.lastState == .idle, state != .idle, self.model.settings.openOnActiveDisplay {
                    self.refreshScreen(preferPointer: true)
                }
                self.lastState = state
                self.update(animated: true)
            }
        }.store(in: &cancellables)
        model.shelf.objectWillChange.sink { [weak self] in
            Task { @MainActor in self?.update(animated: true) }
        }.store(in: &cancellables)
        model.settings.objectWillChange.sink { [weak self] in Task { @MainActor in self?.refreshScreen(); self?.update(animated: true) } }.store(in: &cancellables)
        model.$isOverlayHiddenForCapture.removeDuplicates().sink { [weak self] hidden in
            Task { @MainActor in
                guard let self else { return }
                if hidden { self.panel.orderOut(nil) }
                else { self.update(animated: false); self.panel.orderFrontRegardless() }
            }
        }.store(in: &cancellables)
        screenObserver = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.refreshScreen(); self?.update(animated: false) }
        }
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak model] event in
            guard event.keyCode == 53, let model, case .expanded = model.state else { return event }
            Task { @MainActor in model.send(.dismiss) }
            return nil
        }
        localClickMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self, weak model] event in
            guard let self, let model, case .expanded = model.state,
                  !self.panel.frame.contains(NSEvent.mouseLocation) else { return event }
            Task { @MainActor in model.send(.outsideClicked) }
            return event
        }
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [weak self, weak model] _ in
            Task { @MainActor in
                guard let self, let model, case .expanded = model.state,
                      !self.panel.frame.contains(NSEvent.mouseLocation) else { return }
                model.send(.outsideClicked)
            }
        }
        let pointerEvents: NSEvent.EventTypeMask = [
            .mouseMoved,
            .leftMouseDragged,
            .rightMouseDragged,
            .otherMouseDragged,
            .leftMouseUp
        ]
        localPointerMonitor = NSEvent.addLocalMonitorForEvents(matching: pointerEvents) { [weak self, weak model] event in
            self?.synchronizeHoverWithPointer()
            if event.type == .leftMouseUp {
                Task { @MainActor in model?.send(.interactionChanged(false)) }
            }
            return event
        }
        globalPointerMonitor = NSEvent.addGlobalMonitorForEvents(matching: pointerEvents) { [weak self, weak model] event in
            Task { @MainActor in
                self?.synchronizeHoverWithPointer()
                if event.type == .leftMouseUp {
                    model?.send(.interactionChanged(false))
                }
            }
        }
    }

    func show() { refreshScreen(); update(animated: false); panel.orderFrontRegardless() }

    private func refreshScreen(preferPointer: Bool = false) {
        let screens = NSScreen.screens
        guard !screens.isEmpty else { return }
        let selected: NSScreen?
        if preferPointer {
            selected = screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) }
        } else {
        switch model.settings.displayTarget {
        case .main: selected = screens.first
        case .builtIn: selected = screens.first { (($0.deviceDescription[.init("NSScreenNumber")] as? CGDirectDisplayID).map(CGDisplayIsBuiltin) ?? 0) != 0 }
        case .pointer: selected = screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) }
        case .automatic:
            selected = screens.first { DisplayProfile.make(screen: $0).hasPhysicalNotch } ?? screens.first
        }
        }
        profile = DisplayProfile.make(screen: selected ?? screens[0])
        if let profile {
            model.settings.selectDisplay(id: profile.id)
            model.currentDisplayHasPhysicalNotch = profile.hasPhysicalNotch
            model.currentNotchWidth = profile.hasPhysicalNotch
                ? profile.notchWidth
                : CGFloat(model.settings.displaySettings.artificialNotchWidth)
            model.currentNotchHeight = profile.hasPhysicalNotch
                ? max(profile.screen.safeAreaInsets.top, 1)
                : CGFloat(model.settings.displaySettings.idleHeight)
            model.currentDisplayScale = profile.screen.backingScaleFactor
        }
    }

    private func update(animated: Bool) {
        if profile == nil || model.settings.displayTarget == .pointer { refreshScreen() }
        guard let profile else { return }
        let geometry = NotchGeometry.resolve(
            state: model.state,
            display: profile,
            settings: model.settings.displaySettings,
            shelfItemCount: model.shelf.items.count
        )
        let idle = model.state == .idle
        if let host = panel.contentView as? DropHostingView {
            // On an artificial notch the ambient controls occupy most of the
            // visible height. Reserve only the very top edge for hover-to-open
            // so buttons can be approached from below without expansion.
            host.idleHoverActivationDepth = idle && !profile.hasPhysicalNotch
                ? min(8, max(5, geometry.size.height * 0.24))
                : nil
        }
        let windowHeight = idle ? geometry.hitHeight : geometry.size.height
        let windowWidth = idle ? geometry.hitWidth : geometry.size.width
        let frame = NSRect(x: profile.screen.frame.midX - windowWidth / 2, y: profile.screen.frame.maxY - windowHeight, width: windowWidth, height: windowHeight)
        let duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0.08 : duration(for: model.state)
        guard animated, panel.isVisible else {
            panel.setFrame(frame, display: true)
            synchronizeHoverWithPointer()
            return
        }

        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            context.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 0.8, 0.2, 1)
            context.allowsImplicitAnimation = true
            panel.animator().setFrame(frame, display: true)
        } completionHandler: { [weak self] in
            Task { @MainActor in self?.synchronizeHoverWithPointer() }
        }
    }

    private func synchronizeHoverWithPointer() {
        guard panel.isVisible,
              let host = panel.contentView as? DropHostingView else { return }
        host.synchronizeHover(withScreenLocation: NSEvent.mouseLocation)
    }

    private func duration(for state: NotchState) -> TimeInterval {
        let base: TimeInterval
        switch state { case .idle: base = 0.21; case .glance: base = 0.18; case .compact: base = 0.20; case .expanded: base = 0.24 }
        return base / model.settings.displaySettings.animationSpeed
    }
}
