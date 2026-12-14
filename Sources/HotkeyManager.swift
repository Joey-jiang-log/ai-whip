import Carbon
import CoreGraphics
import Foundation

public final class HotkeyManager {
    private static let signature: OSType = 0x41495748 // 'AIWH'
    private static let primaryHotKeyID: UInt32 = 1
    private static let escalateHotKeyID: UInt32 = 2

    private var eventHandlerRef: EventHandlerRef?
    private var primaryHotKeyRef: EventHotKeyRef?
    private var escalateHotKeyRef: EventHotKeyRef?

    private var eventTap: CFMachPort?
    private var eventTapRunLoopSource: CFRunLoopSource?
    private var detector = RightOptionTapDetector()
    private var currentPreset: HotkeyPreset = .rightOption

    public var onPrimaryTrigger: (() -> Void)?
    public var onEscalateTrigger: (() -> Void)?

    public init() {}

    deinit {
        unregisterAll()
        if let handler = eventHandlerRef {
            RemoveEventHandler(handler)
            eventHandlerRef = nil
        }
    }

    public func register(preset: HotkeyPreset) {
        currentPreset = preset
        unregisterAll()

        if preset.usesSingleKeyTap {
            installEventTapIfNeeded()
        } else {
            installCarbonHandlerIfNeeded()
            registerCarbonPreset(preset)
        }
    }

    public func ensureActive() {
        if currentPreset.usesSingleKeyTap && eventTap == nil {
            installEventTapIfNeeded()
        }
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
        removeEventTap()
        detector.reset()
    }

    private func registerCarbonPreset(_ preset: HotkeyPreset) {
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

    private func installEventTapIfNeeded() {
        guard eventTap == nil else { return }

        let mask = CGEventMask(1 << CGEventType.flagsChanged.rawValue)
            | CGEventMask(1 << CGEventType.keyDown.rawValue)
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()

        let callback: CGEventTapCallBack = { _, type, event, userInfo -> Unmanaged<CGEvent>? in
            guard let userInfo else { return Unmanaged.passUnretained(event) }
            let manager = Unmanaged<HotkeyManager>.fromOpaque(userInfo).takeUnretainedValue()

            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                if let tap = manager.eventTap {
                    CGEvent.tapEnable(tap: tap, enable: true)
                }
                return Unmanaged.passUnretained(event)
            }

            if type == .keyDown {
                manager.detector.handleNonModifierKeyDown()
                return Unmanaged.passUnretained(event)
            }

            if type == .flagsChanged {
                let keyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
                let flags = event.flags
                let action = manager.detector.handleFlagsChanged(
                    keyCode: keyCode,
                    optionPressed: flags.contains(.maskAlternate),
                    shiftPressed: flags.contains(.maskShift),
                    controlPressed: flags.contains(.maskControl),
                    commandPressed: flags.contains(.maskCommand),
                    now: CFAbsoluteTimeGetCurrent()
                )

                switch action {
                case .primary:
                    DispatchQueue.main.async {
                        manager.onPrimaryTrigger?()
                    }
                case .escalate:
                    DispatchQueue.main.async {
                        manager.onEscalateTrigger?()
                    }
                case .none:
                    break
                }
            }

            return Unmanaged.passUnretained(event)
        }

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: callback,
            userInfo: selfPtr
        ) else {
            return
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)

        eventTap = tap
        eventTapRunLoopSource = source
    }

    private func removeEventTap() {
        if let source = eventTapRunLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            eventTapRunLoopSource = nil
        }
        if let tap = eventTap {
            CFMachPortInvalidate(tap)
            eventTap = nil
        }
    }

    private func installCarbonHandlerIfNeeded() {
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
