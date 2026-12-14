import AppKit
import ApplicationServices
import Carbon
import CoreGraphics
import Foundation

public enum BridgeOutcome: Equatable, Sendable {
    case replacedInPlace(isEmptySeed: Bool, autoSent: Bool)
    case copiedForTerminal
    case missingPermission
}

private struct ClipboardSnapshot {
    private struct ItemData {
        let entries: [(NSPasteboard.PasteboardType, Data)]
    }

    private let items: [ItemData]

    init(from pasteboard: NSPasteboard) {
        let skippedPrefixes = [
            "com.apple.is-promised",
            "com.apple.Pasteboard-transient",
            "dyn."
        ]

        var captured: [ItemData] = []
        for item in pasteboard.pasteboardItems ?? [] {
            var entries: [(NSPasteboard.PasteboardType, Data)] = []
            for type in item.types {
                let raw = type.rawValue
                if skippedPrefixes.contains(where: { raw.hasPrefix($0) }) {
                    continue
                }
                if let data = item.data(forType: type) {
                    entries.append((type, data))
                }
            }
            if !entries.isEmpty {
                captured.append(ItemData(entries: entries))
            }
        }
        self.items = captured
    }

    func restore(to pasteboard: NSPasteboard) {
        pasteboard.clearContents()
        guard !items.isEmpty else { return }

        let restoredItems: [NSPasteboardItem] = items.map { itemData in
            let pbItem = NSPasteboardItem()
            for (type, data) in itemData.entries {
                pbItem.setData(data, forType: type)
            }
            return pbItem
        }
        pasteboard.writeObjects(restoredItems)
    }
}

public enum TextBridge {
    private static let workerQueue = DispatchQueue(label: "com.aiwhip.textbridge", qos: .userInteractive)

    private static let ptyTerminalBundleIDs: Set<String> = [
        "com.apple.Terminal",
        "com.googlecode.iterm2",
        "com.mitchellh.ghostty",
        "org.alacritty",
        "io.alacritty",
        "net.kovidgoyal.kitty",
        "com.github.wez.wezterm",
        "co.zeit.hyper"
    ]

    public static func isAccessibilityTrusted(prompt: Bool = false) -> Bool {
        if prompt {
            let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
            return AXIsProcessTrustedWithOptions(options)
        }
        return AXIsProcessTrusted()
    }

    public static func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    @MainActor
    public static func frontmostAppContext() -> FrontmostAppContext {
        guard let frontApp = NSWorkspace.shared.frontmostApplication else {
            return FrontmostAppContext(bundleID: "", appName: "", windowTitle: "", documentURL: "")
        }

        let bundleID = frontApp.bundleIdentifier ?? ""
        let appName = frontApp.localizedName ?? ""
        var windowTitle = ""
        var documentURL = ""

        let appElement = AXUIElementCreateApplication(frontApp.processIdentifier)
        var winRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(appElement, kAXFocusedWindowAttribute as CFString, &winRef) == .success,
           let winRef {
            let winElement = winRef as! AXUIElement
            var titleRef: CFTypeRef?
            if AXUIElementCopyAttributeValue(winElement, kAXTitleAttribute as CFString, &titleRef) == .success,
               let title = titleRef as? String {
                windowTitle = title
            }
            var docRef: CFTypeRef?
            if AXUIElementCopyAttributeValue(winElement, kAXDocumentAttribute as CFString, &docRef) == .success,
               let doc = docRef as? String {
                documentURL = doc
            }
        }

        return FrontmostAppContext(
            bundleID: bundleID,
            appName: appName,
            windowTitle: windowTitle,
            documentURL: documentURL
        )
    }

    @MainActor
    public static func focusedInputScreenRect() -> CGRect {
        let primaryHeight = NSScreen.screens.first(where: { $0.frame.origin == .zero })?.frame.height
            ?? NSScreen.main?.frame.height
            ?? 900

        let frontApp = NSWorkspace.shared.frontmostApplication
        let appElement = frontApp.map { AXUIElementCreateApplication($0.processIdentifier) }
        var windowRect: CGRect?

        if let appElement {
            var winRef: CFTypeRef?
            if AXUIElementCopyAttributeValue(appElement, kAXFocusedWindowAttribute as CFString, &winRef) == .success,
               let winRef,
               let winAxRect = readAXRect(from: winRef as! AXUIElement) {
                windowRect = convertAXToAppKit(winAxRect, primaryScreenHeight: primaryHeight)
            }
        }

        if let focusedElement = resolveFocusedAXElement(appElement: appElement) {
            var chain: [CGRect] = []
            var cursor: AXUIElement? = focusedElement

            for _ in 0..<7 {
                guard let current = cursor else { break }
                if let axRect = readAXRect(from: current) {
                    chain.append(convertAXToAppKit(axRect, primaryScreenHeight: primaryHeight))
                }
                var parentRef: CFTypeRef?
                if AXUIElementCopyAttributeValue(current, kAXParentAttribute as CFString, &parentRef) == .success,
                   let parentRef {
                    cursor = (parentRef as! AXUIElement)
                } else {
                    cursor = nil
                }
            }

            if let resolved = ComposerRectResolver.selectBestComposerRect(chain: chain, windowRect: windowRect) {
                return resolved
            }
        }

        if let winRect = windowRect {
            let width = min(720, max(280, winRect.width * 0.68))
            return CGRect(
                x: winRect.midX - width * 0.5,
                y: winRect.minY + 22,
                width: width,
                height: 96
            )
        }

        let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
        let visible = screen?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1280, height: 800)
        return CGRect(
            x: visible.midX - 260,
            y: visible.minY + visible.height * 0.16,
            width: 520,
            height: 76
        )
    }

    private static func resolveFocusedAXElement(appElement: AXUIElement?) -> AXUIElement? {
        let systemWide = AXUIElementCreateSystemWide()
        var focusedRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(systemWide, kAXFocusedUIElementAttribute as CFString, &focusedRef) == .success,
           let focusedRef {
            return (focusedRef as! AXUIElement)
        }

        if let appElement {
            var appFocusedRef: CFTypeRef?
            if AXUIElementCopyAttributeValue(appElement, kAXFocusedUIElementAttribute as CFString, &appFocusedRef) == .success,
               let appFocusedRef {
                return (appFocusedRef as! AXUIElement)
            }

            // Wake up lazy Accessibility trees in Electron / Chromium apps if not yet exposed.
            AXUIElementSetAttributeValue(appElement, "AXManualAccessibility" as CFString, kCFBooleanTrue)
            var manualFocusedRef: CFTypeRef?
            if AXUIElementCopyAttributeValue(appElement, kAXFocusedUIElementAttribute as CFString, &manualFocusedRef) == .success,
               let manualFocusedRef {
                return (manualFocusedRef as! AXUIElement)
            }
        }

        return nil
    }

    private static func readAXRect(from element: AXUIElement) -> CGRect? {
        var posRef: CFTypeRef?
        var sizeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &posRef) == .success,
              AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeRef) == .success,
              let posRef, let sizeRef else {
            return nil
        }

        var point = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(posRef as! AXValue, .cgPoint, &point),
              AXValueGetValue(sizeRef as! AXValue, .cgSize, &size),
              size.width > 1, size.height > 1 else {
            return nil
        }
        return CGRect(origin: point, size: size)
    }

    private static func convertAXToAppKit(_ axRect: CGRect, primaryScreenHeight: CGFloat) -> CGRect {
        let appKitY = primaryScreenHeight - axRect.origin.y - axRect.size.height
        return CGRect(x: axRect.origin.x, y: appKitY, width: axRect.size.width, height: axRect.size.height)
    }

    public static func performTransform(
        transform: @escaping (String) async -> String,
        autoSend: Bool
    ) async -> BridgeOutcome {
        guard isAccessibilityTrusted(prompt: false) else {
            return .missingPermission
        }

        let frontBundleID = await MainActor.run {
            NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? ""
        }
        let isPTYTerminal = ptyTerminalBundleIDs.contains(frontBundleID)

        await waitForModifiersReleased(timeoutMs: 360)

        let snapshot = await MainActor.run {
            ClipboardSnapshot(from: NSPasteboard.general)
        }

        let captureResult = await captureText(isPTYTerminal: isPTYTerminal)
        let rewritten = await transform(captureResult.text)

        let writtenChangeCount = await MainActor.run { () -> Int in
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.setString(rewritten, forType: .string)
            return pb.changeCount
        }

        if isPTYTerminal && captureResult.hadSelection {
            return .copiedForTerminal
        }

        await sleepMs(25)
        await postSyntheticKey(keyCode: CGKeyCode(kVK_ANSI_V), flags: .maskCommand)

        if autoSend {
            await sleepMs(90)
            await postSyntheticKey(keyCode: CGKeyCode(kVK_Return), flags: [])
        }

        scheduleRestore(snapshot: snapshot, expectedChangeCount: writtenChangeCount)

        let isEmptySeed = captureResult.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return .replacedInPlace(isEmptySeed: isEmptySeed, autoSent: autoSend)
    }

    private static func captureText(
        isPTYTerminal: Bool
    ) async -> (text: String, hadSelection: Bool) {
        let initialCount = await MainActor.run { NSPasteboard.general.changeCount }

        // First probe selection via Cmd+C so explicit user selection is respected cleanly.
        await postSyntheticKey(keyCode: CGKeyCode(kVK_ANSI_C), flags: .maskCommand)
        if let selected = await waitForClipboardString(baselineChangeCount: initialCount, timeoutMs: 145) {
            return (selected, true)
        }

        if isPTYTerminal {
            // In raw PTY terminals, Cmd+A selects scrollback history instead of prompt text.
            // Fall back to empty text so a standalone scold prompt is pasted at the cursor.
            return ("", false)
        }

        let beforeSelectAllCount = await MainActor.run { NSPasteboard.general.changeCount }
        await postSyntheticKey(keyCode: CGKeyCode(kVK_ANSI_A), flags: .maskCommand)
        await sleepMs(45)
        await postSyntheticKey(keyCode: CGKeyCode(kVK_ANSI_C), flags: .maskCommand)

        if let allText = await waitForClipboardString(baselineChangeCount: beforeSelectAllCount, timeoutMs: 180) {
            return (allText, false)
        }

        return ("", false)
    }

    private static func waitForClipboardString(
        baselineChangeCount: Int,
        timeoutMs: Int
    ) async -> String? {
        let stepMs = 15
        let attempts = max(1, timeoutMs / stepMs)
        for _ in 0..<attempts {
            await sleepMs(stepMs)
            let result: String? = await MainActor.run {
                let pb = NSPasteboard.general
                guard pb.changeCount != baselineChangeCount else { return nil }
                return pb.string(forType: .string) ?? ""
            }
            if let result {
                return result
            }
        }
        return nil
    }

    private static func waitForModifiersReleased(timeoutMs: Int) async {
        let watched: CGEventFlags = [.maskControl, .maskAlternate, .maskShift, .maskCommand]
        let stepMs = 15
        let attempts = max(1, timeoutMs / stepMs)

        for _ in 0..<attempts {
            let active = CGEventSource.flagsState(.combinedSessionState)
            if active.intersection(watched).isEmpty {
                return
            }
            await sleepMs(stepMs)
        }
    }

    private static func postSyntheticKey(keyCode: CGKeyCode, flags: CGEventFlags) async {
        await withCheckedContinuation { continuation in
            workerQueue.async {
                let source = CGEventSource(stateID: .privateState)
                if let keyDown = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true) {
                    keyDown.flags = flags
                    keyDown.post(tap: .cghidEventTap)
                }
                usleep(8_000)
                if let keyUp = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false) {
                    keyUp.flags = flags
                    keyUp.post(tap: .cghidEventTap)
                }
                continuation.resume()
            }
        }
    }

    private static func scheduleRestore(
        snapshot: ClipboardSnapshot,
        expectedChangeCount: Int
    ) {
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(260)) {
            let pb = NSPasteboard.general
            guard pb.changeCount == expectedChangeCount else { return }
            snapshot.restore(to: pb)
        }
    }

    private static func sleepMs(_ ms: Int) async {
        try? await Task.sleep(nanoseconds: UInt64(ms) * 1_000_000)
    }
}
