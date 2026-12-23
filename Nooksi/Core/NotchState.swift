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
    case compact(NotchModule)
    case expanded(NotchModule)
}

enum NotchEvent: Sendable {
    case hoverChanged(Bool)
    case hoverDelayElapsed
    case clicked
    case openExpanded(NotchModule)
    case openCompact(NotchModule)
    case dismiss
    case outsideClicked
    case shortcut
    case dragChanged(Bool)
    case dragExpansionElapsed
    case filesDropped(Int)
    case dropConfirmationElapsed
    case interactionChanged(Bool)
    case auxiliarySurfaceChanged(Bool)
    case pinToggled
    case mediaAvailabilityChanged(Bool)
    case activity(ActivityDescriptor)
    case autoClose
    case selectModule(NotchModule)
}

struct NotchStateReducer: Sendable {
    private(set) var state: NotchState = .idle
    private(set) var isHovering = false
    private(set) var isDragging = false
    private(set) var isInteracting = false
    private(set) var isAuxiliarySurfacePresented = false
    private(set) var isPinned = false
    private(set) var hasControllableMedia = false
    private(set) var selectedModule: NotchModule = .media
    private(set) var useCompactOnHover = false
    private var stateBeforeDrag: NotchState?
    private var stateBeforeCalendarGlance: NotchState?
    private var availableModules = NotchModule.allCases
    private var manuallySelectedCompactModule: NotchModule?
    private var isHoverPresentation = false

    init(selectedModule: NotchModule = .media, useCompactOnHover: Bool = false) {
        self.selectedModule = selectedModule
        self.useCompactOnHover = useCompactOnHover
    }
    mutating func setPreferredModule(_ module: NotchModule) { selectedModule = module }
    mutating func setAvailableModules(_ modules: [NotchModule]) {
        availableModules = modules.isEmpty ? [.media] : modules
        if !availableModules.contains(selectedModule) { selectedModule = availableModules[0] }
    }
    mutating func setUseCompactOnHover(_ enabled: Bool) { useCompactOnHover = enabled }

    var canCloseAutomatically: Bool {
        !isHovering && !isDragging && !isInteracting && !isAuxiliarySurfacePresented && !isPinned
    }

    @discardableResult
    mutating func reduce(_ event: NotchEvent) -> NotchState {
        switch event {
        case .hoverChanged(let inside):
            isHovering = inside
            if !inside { manuallySelectedCompactModule = nil }
            if !inside, canCloseAutomatically {
                switch state {
                case .compact:
                    state = .idle
                    isHoverPresentation = false
                case .expanded where isHoverPresentation:
                    state = .idle
                    isHoverPresentation = false
                default:
                    break
                }
            }

        case .hoverDelayElapsed:
            guard isHovering, !isDragging else { break }
            switch state {
            case .idle, .glance:
                isHoverPresentation = true
                state = contextualHoverState
            case .compact, .expanded:
                break
            }

        case .clicked:
            guard !isDragging else { break }
            switch state {
            case .expanded:
                if canCloseAutomatically {
                    state = .idle
                    isHoverPresentation = false
                }
            case .compact:
                state = .expanded(selectedModule)
            default:
                isHoverPresentation = false
                state = .expanded(selectedModule)
            }

        case .openExpanded(let module):
            guard !isDragging else { break }
            isHoverPresentation = false
            selectedModule = module
            manuallySelectedCompactModule = nil
            state = .expanded(module)

        case .openCompact(let module):
            guard isHovering, !isDragging else { break }
            manuallySelectedCompactModule = module
            isHoverPresentation = true
            state = .compact(module)

        case .dismiss:
            guard !isDragging else { break }
            isPinned = false
            isInteracting = false
            isHoverPresentation = false
            state = .idle

        case .outsideClicked:
            if canCloseAutomatically {
                isHoverPresentation = false
                state = .idle
            }

        case .shortcut:
            guard !isDragging else { break }
            if case .expanded = state {
                isPinned = false
                isHoverPresentation = false
                state = .idle
            } else {
                isHoverPresentation = false
                state = .expanded(selectedModule)
            }

        case .dragChanged(let active):
            if active {
                guard !isDragging else { break }
                stateBeforeDrag = state
                isDragging = true
                state = .compact(.shelf)
            } else if isDragging {
                isDragging = false
                restoreStateAfterCancelledDrag()
                stateBeforeDrag = nil
            }

        case .dragExpansionElapsed:
            if isDragging { state = .expanded(.shelf) }

        case .filesDropped(let count):
            isDragging = false
            isPinned = false
            manuallySelectedCompactModule = nil
            stateBeforeDrag = nil
            isHoverPresentation = false
            state = .glance(.shelf(count: count))

        case .dropConfirmationElapsed:
            isHoverPresentation = false
            state = hasControllableMedia ? .compact(.media) : .idle

        case .interactionChanged(let active):
            isInteracting = active
            if !active, isHoverPresentation, canCloseAutomatically {
                state = .idle
                isHoverPresentation = false
            }

        case .auxiliarySurfaceChanged(let presented):
            isAuxiliarySurfacePresented = presented
            if !presented, isHoverPresentation, canCloseAutomatically {
                state = .idle
                isHoverPresentation = false
            }

        case .pinToggled:
            if case .expanded = state { isPinned.toggle() }

        case .mediaAvailabilityChanged(let available):
            hasControllableMedia = available
            if isHovering, !isDragging, case .compact = state {
                state = .compact(manuallySelectedCompactModule ?? contextualCompactModule)
            }

        case .activity(let activity):
            // Passive media metadata and system-volume changes update their
            // models in the background, but never change presentation state.
            if activity.kind == .media || activity.id == "system.volume" || activity.id == "system.mute" {
                break
            }
            if activity.kind == .calendar {
                guard canCloseAutomatically else { break }
                if case .expanded = state { break }
                if case .glance = state { break }
                stateBeforeCalendarGlance = state
            }
            guard !isDragging else { break }
            if case .expanded = state { break }
            if isHovering, hasControllableMedia {
                if let manuallySelectedCompactModule {
                    state = .compact(manuallySelectedCompactModule)
                } else {
                    state = useCompactOnHover ? .compact(.media) : .expanded(.media)
                }
                isHoverPresentation = true
                break
            }
            isHoverPresentation = false
            state = .glance(activity)

        case .autoClose:
            if canCloseAutomatically {
                isHoverPresentation = false
                if case .glance(let activity) = state, activity.kind == .calendar {
                    state = stateBeforeCalendarGlance ?? .idle
                } else { state = .idle }
                stateBeforeCalendarGlance = nil
            }

        case .selectModule(let module):
            guard !isDragging else { break }
            selectedModule = module
            state = .expanded(module)
        }
        return state
    }

    private var contextualCompactModule: NotchModule {
        if hasControllableMedia, availableModules.contains(.media) { return .media }
        if availableModules.contains(.shelf) { return .shelf }
        return availableModules.contains(selectedModule) ? selectedModule : availableModules[0]
    }

    private var contextualHoverState: NotchState {
        useCompactOnHover
            ? .compact(contextualCompactModule)
            : .expanded(contextualCompactModule)
    }

    private mutating func restoreStateAfterCancelledDrag() {
        if let stateBeforeDrag {
            switch stateBeforeDrag {
            case .expanded:
                if isHoverPresentation, canCloseAutomatically {
                    state = .idle
                    isHoverPresentation = false
                } else {
                    state = stateBeforeDrag
                }
                return
            case .compact(let module):
                state = isHovering ? .compact(module) : .idle
                if !isHovering { isHoverPresentation = false }
                return
            default:
                break
            }
        }
        if isHovering {
            state = contextualHoverState
            isHoverPresentation = true
        } else {
            state = .idle
            isHoverPresentation = false
        }
    }
}
