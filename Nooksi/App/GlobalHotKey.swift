import Carbon.HIToolbox
import Foundation

@MainActor
final class GlobalHotKey {
    private static var active: [UInt32: GlobalHotKey] = [:]
    private static var sharedHandler: EventHandlerRef?
    private let id: UInt32
    private var hotKey: EventHotKeyRef?
    var action: (() -> Void)?

    init(id: UInt32 = 1) { self.id = id }

    @discardableResult
    func register(keyCode: UInt32, modifiers: UInt32 = UInt32(cmdKey | optionKey)) -> OSStatus {
        unregister()
        Self.installHandlerIfNeeded()
        let signature = OSType(0x4E_42_4F_58) // NBOX
        let status = RegisterEventHotKey(
            keyCode,
            modifiers,
            EventHotKeyID(signature: signature, id: id),
            GetApplicationEventTarget(),
            0,
            &hotKey
        )
        if status == noErr {
            Self.active[id] = self
        } else {
            hotKey = nil
            Self.removeHandlerIfUnused()
        }
        return status
    }

    func unregister() {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        hotKey = nil
        Self.active[id] = nil
        Self.removeHandlerIfUnused()
    }

    private static func removeHandlerIfUnused() {
        if active.isEmpty, let handler = sharedHandler {
            RemoveEventHandler(handler)
            sharedHandler = nil
        }
    }

    private static func installHandlerIfNeeded() {
        guard sharedHandler == nil else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            guard let event else { return OSStatus(eventNotHandledErr) }
            var identifier = EventHotKeyID()
            let status = GetEventParameter(
                event,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &identifier
            )
            guard status == noErr else { return status }
            let id = identifier.id
            Task { @MainActor in GlobalHotKey.active[id]?.action?() }
            return noErr
        }, 1, &spec, nil, &sharedHandler)
    }
}
