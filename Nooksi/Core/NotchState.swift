import Foundation

enum NotchModule: String, Codable, CaseIterable, Sendable {
    case media
    case shelf
    case screenshots
    case agenda
}

enum SystemActivityKind: String, Codable, Sendable {
    case volume, brightness, mute, keyboardBrightness, battery, charging, audioDevice
}

enum NotchState: Equatable, Sendable {
    case idle
    case glance(ActivityDescriptor)
    case expanded(NotchModule)
}

enum NotchEvent: Sendable {
    case hoverChanged(Bool)
    case hoverDelayElapsed
    case clicked
    case openExpanded(NotchModule)
    case dismiss
    case outsideClicked
    case shortcut
    case dragChanged(Bool)
    case filesDropped(Int)
    case dropConfirmationElapsed
    case interactionChanged(Bool)
    case auxiliarySurfaceChanged(Bool)
    case pinToggled
    case activity(ActivityDescriptor)
    case autoClose
    case selectModule(NotchModule)
}

/// The single source of truth for what the island shows. While idle,
/// `isHovering` alone makes the island grow slightly; dwelling opens it.
struct NotchStateReducer: Sendable {
    private(set) var state: NotchState = .idle
    private(set) var isHovering = false
    private(set) var isDragging = false
    private(set) var isInteracting = false
    private(set) var isAuxiliarySurfacePresented = false
    private(set) var isPinned = false
    private(set) var selectedModule: NotchModule = .media
    private var stateBeforeDrag: NotchState?
    /// Set when the pointer left while something kept the island open. The
    /// island then closes as soon as that interaction ends.
    private var closesWhenReleased = false
    private var availableModules = NotchModule.allCases

    init(selectedModule: NotchModule = .media) { self.selectedModule = selectedModule }

    mutating func setPreferredModule(_ module: NotchModule) { selectedModule = module }
    mutating func setAvailableModules(_ modules: [NotchModule]) {
        availableModules = modules.isEmpty ? [.media] : modules
        if !availableModules.contains(selectedModule) { selectedModule = availableModules[0] }
    }

    var canCloseAutomatically: Bool {
        !isHovering && !isDragging && !isInteracting && !isAuxiliarySurfacePresented && !isPinned
    }

    @discardableResult
    mutating func reduce(_ event: NotchEvent) -> NotchState {
        switch event {
        case .hoverChanged(let inside):
            let wasHovering = isHovering
            isHovering = inside
            if inside { closesWhenReleased = false; break }
            guard wasHovering, case .expanded = state else { break }
            if canCloseAutomatically { state = .idle }
            else { closesWhenReleased = true }

        case .hoverDelayElapsed:
            guard isHovering, !isDragging else { break }
            if case .expanded = state { break }
            state = .expanded(homeModule)

        case .clicked:
            guard !isDragging else { break }
            if case .expanded = state { break }
            state = .expanded(homeModule)

        case .openExpanded(let module), .selectModule(let module):
            guard !isDragging else { break }
            selectedModule = module
            state = .expanded(module)

        case .dismiss:
            guard !isDragging else { break }
            isPinned = false
            isInteracting = false
            closesWhenReleased = false
            state = .idle

        case .outsideClicked:
            if canCloseAutomatically { state = .idle }

        case .shortcut:
            guard !isDragging else { break }
            if case .expanded = state {
                isPinned = false
                closesWhenReleased = false
                state = .idle
            } else {
                state = .expanded(selectedModule)
            }

        case .dragChanged(let active):
            if active {
                guard !isDragging else { break }
                stateBeforeDrag = state
                isDragging = true
                state = .expanded(.shelf)
            } else if isDragging {
                isDragging = false
                if case .expanded = stateBeforeDrag, isPinned || isHovering {
                    state = stateBeforeDrag ?? .idle
                } else {
                    state = .idle
                }
                stateBeforeDrag = nil
            }

        case .filesDropped(let count):
            isDragging = false
            isPinned = false
            stateBeforeDrag = nil
            state = .glance(.shelf(count: count))

        case .dropConfirmationElapsed:
            if case .glance(let activity) = state, activity.kind == .shelf { state = .idle }

        case .interactionChanged(let active):
            isInteracting = active
            closeIfReleased()

        case .auxiliarySurfaceChanged(let presented):
            isAuxiliarySurfacePresented = presented
            closeIfReleased()

        case .pinToggled:
            if case .expanded = state { isPinned.toggle() }

        case .activity(let activity):
            // Media metadata and volume have their own quiet presentation in
            // the idle island and never change the state.
            if activity.kind == .media || activity.id == "system.volume" || activity.id == "system.mute" { break }
            // Never pull the surface away from under the pointer.
            guard canCloseAutomatically else { break }
            if case .expanded = state { break }
            if activity.kind == .calendar, case .glance = state { break }
            state = .glance(activity)

        case .autoClose:
            if canCloseAutomatically { state = .idle }
        }
        return state
    }

    private var homeModule: NotchModule {
        availableModules.contains(.media) ? .media : selectedModule
    }

    private mutating func closeIfReleased() {
        guard closesWhenReleased, canCloseAutomatically else { return }
        closesWhenReleased = false
        if case .expanded = state { state = .idle }
    }
}
