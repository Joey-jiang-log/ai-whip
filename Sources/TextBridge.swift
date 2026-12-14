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
