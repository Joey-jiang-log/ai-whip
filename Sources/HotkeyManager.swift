import Carbon
import Foundation

public final class HotkeyManager {
    private static let signature: OSType = 0x41495748 // 'AIWH'
    private static let primaryHotKeyID: UInt32 = 1
    private static let escalateHotKeyID: UInt32 = 2

    private var eventHandlerRef: EventHandlerRef?
    private var primaryHotKeyRef: EventHotKeyRef?
    private var escalateHotKeyRef: EventHotKeyRef?

    public var onPrimaryTrigger: (() -> Void)?
    public var onEscalateTrigger: (() -> Void)?

    public init() {
        installHandlerIfNeeded()
    }

    deinit {
        unregisterAll()
        if let handler = eventHandlerRef {
            RemoveEventHandler(handler)
            eventHandlerRef = nil
        }
    }

    public func register(preset: HotkeyPreset) {
        installHandlerIfNeeded()
        unregisterAll()

        let keyCode = preset.keyCode
        let primaryMods = carbonModifiers(from: preset.primaryModifiers)
        let escalateMods = carbonModifiers(from: preset.escalateModifiers)

        let primaryID = EventHotKeyID(signature: Self.signature, id: Self.primaryHotKeyID)
        RegisterEventHotKey(
            keyCode,
            primaryMods,
            primaryID,
            GetApplicationEventTarget(),
            0,
            &primaryHotKeyRef
        )

        let escalateID = EventHotKeyID(signature: Self.signature, id: Self.escalateHotKeyID)
        RegisterEventHotKey(
            keyCode,
            escalateMods,
            escalateID,
            GetApplicationEventTarget(),
            0,
            &escalateHotKeyRef
        )
    }

    public func unregisterAll() {
        if let ref = primaryHotKeyRef {
            UnregisterEventHotKey(ref)
            primaryHotKeyRef = nil
        }
        if let ref = escalateHotKeyRef {
            UnregisterEventHotKey(ref)
            escalateHotKeyRef = nil
        }
    }

    private func installHandlerIfNeeded() {
        guard eventHandlerRef == nil else { return }

        var eventSpec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        let callback: EventHandlerUPP = { _, event, userData -> OSStatus in
            guard let userData, let event else { return OSStatus(eventNotHandledErr) }
            let manager = Unmanaged<HotkeyManager>.fromOpaque(userData).takeUnretainedValue()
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
            guard status == noErr, hotKeyID.signature == HotkeyManager.signature else {
                return OSStatus(eventNotHandledErr)
            }

            switch hotKeyID.id {
            case HotkeyManager.primaryHotKeyID:
                DispatchQueue.main.async {
                    manager.onPrimaryTrigger?()
                }
                return noErr
            case HotkeyManager.escalateHotKeyID:
                DispatchQueue.main.async {
                    manager.onEscalateTrigger?()
                }
                return noErr
            default:
                return OSStatus(eventNotHandledErr)
            }
        }

        InstallEventHandler(
            GetApplicationEventTarget(),
            callback,
            1,
            &eventSpec,
            selfPtr,
            &eventHandlerRef
        )
    }

    private func carbonModifiers(from modifiers: HotkeyModifiers) -> UInt32 {
        var result: UInt32 = 0
        if modifiers.contains(.control) { result |= UInt32(controlKey) }
        if modifiers.contains(.option) { result |= UInt32(optionKey) }
        if modifiers.contains(.shift) { result |= UInt32(shiftKey) }
        if modifiers.contains(.command) { result |= UInt32(cmdKey) }
        return result
    }
}
