import Carbon.HIToolbox
import Foundation

/// Registers a system-wide hotkey with Carbon `RegisterEventHotKey`. Needs no extra permissions.
@MainActor
public final class GlobalHotKey {
    private static var nextID: UInt32 = 1

    private let registration: Registration

    public init?(keyCode: UInt32, modifiers: UInt32, handler: @escaping @MainActor () -> Void) {
        let id = Self.nextID
        Self.nextID += 1
        let registration = Registration(id: id, handler: handler)

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        var handlerRef: EventHandlerRef?
        let installStatus = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, userData in
                guard let event, let userData else { return OSStatus(eventNotHandledErr) }
                var hotKeyID = EventHotKeyID()
                let status = GetEventParameter(
                    event,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hotKeyID
                )
                guard status == noErr else { return status }
                let registration = Unmanaged<Registration>.fromOpaque(userData).takeUnretainedValue()
                guard hotKeyID.id == registration.id else { return OSStatus(eventNotHandledErr) }
                Task { @MainActor in
                    registration.fire()
                }
                return noErr
            },
            1,
            &eventType,
            Unmanaged.passUnretained(registration).toOpaque(),
            &handlerRef
        )
        guard installStatus == noErr else { return nil }

        var hotKeyRef: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: OSType(0x4D434559), id: id) // "MCEY"
        let registerStatus = RegisterEventHotKey(
            keyCode,
            modifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )
        guard registerStatus == noErr else {
            if let handlerRef { RemoveEventHandler(handlerRef) }
            return nil
        }

        registration.handlerRef = handlerRef
        registration.hotKeyRef = hotKeyRef
        self.registration = registration
    }

    deinit {
        registration.unregister()
    }

    /// Shared between the Carbon callback and the owning hotkey. Mutable state is only touched
    /// during init and deinit; the handler only runs on the main actor.
    private final class Registration: @unchecked Sendable {
        let id: UInt32
        private let handler: @MainActor () -> Void
        var handlerRef: EventHandlerRef?
        var hotKeyRef: EventHotKeyRef?

        init(id: UInt32, handler: @escaping @MainActor () -> Void) {
            self.id = id
            self.handler = handler
        }

        @MainActor
        func fire() {
            handler()
        }

        func unregister() {
            if let hotKeyRef { UnregisterEventHotKey(hotKeyRef) }
            if let handlerRef { RemoveEventHandler(handlerRef) }
            hotKeyRef = nil
            handlerRef = nil
        }
    }
}
