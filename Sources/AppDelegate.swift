import AppKit
import CoreGraphics
import Foundation
import SwiftUI

@main
enum AiWhipApp {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let delegate = AppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) {
            app.run()
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private static let showPanelNotification = Notification.Name("com.aiwhip.desktop.showPanel")

    private let settings = AppSettings()
    private let session = RewriteSession()
    private let hotkeyManager = HotkeyManager()
    private let hudOverlay = HudOverlay()
    private let impactOverlay = ImpactOverlay()
    private let soundFX = SoundFX()

    private var statusItem: NSStatusItem?
    private var popover: NSPopover?
    private var floatingPanel: NSPanel?
    private var controller: AppController?
    private var permissionTimer: Timer?
    private var distributedObserver: NSObjectProtocol?
    private var isTransforming = false
    private var testVfxCombo = 0

    func applicationDidFinishLaunching(_ notification: Notification) {
        if terminateIfDuplicateInstance() {
            return
        }

        let trusted = TextBridge.isAccessibilityTrusted(prompt: false)
        let controller = AppController(
            settings: settings,
            isAccessibilityTrusted: trusted,
            onHotkeyPresetChanged: { [weak self] preset in
                self?.hotkeyManager.register(preset: preset)
                self?.hotkeyManager.ensureActive()
                self?.statusItem?.button?.toolTip = "催AI — 按 \(preset.displayLabel) 原地替你骂 AI"
                self?.hudOverlay.show(title: "快捷键已切换为 \(preset.displayLabel)")
            },
            onRequestPermission: { [weak self] in
                _ = TextBridge.isAccessibilityTrusted(prompt: true)
                TextBridge.openAccessibilitySettings()
                self?.startPermissionPollingIfNeeded()
            },
            onRefreshPermission: { [weak self] in
                self?.refreshPermissionStatus(showFeedback: true)
            },
            onTestVfx: { [weak self] level in
                self?.triggerTestVfx(level: level)
            },
            onQuit: {
                NSApplication.shared.terminate(nil)
            }
        )
        self.controller = controller

        distributedObserver = DistributedNotificationCenter.default().addObserver(
            forName: Self.showPanelNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.showFloatingPanel()
            }
        }

        setupStatusItem(controller: controller)
        setupHotkeys()

        if !trusted {
            startPermissionPollingIfNeeded()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                self?.openPopoverOrFallback()
            }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showFloatingPanel()
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        permissionTimer?.invalidate()
        if let observer = distributedObserver {
            DistributedNotificationCenter.default().removeObserver(observer)
            distributedObserver = nil
        }
        hotkeyManager.unregisterAll()
    }

    private func terminateIfDuplicateInstance() -> Bool {
        guard let bundleID = Bundle.main.bundleIdentifier else { return false }
        let currentPID = ProcessInfo.processInfo.processIdentifier
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            .filter { $0.processIdentifier != currentPID }
        if !others.isEmpty {
            DistributedNotificationCenter.default().post(name: Self.showPanelNotification, object: nil)
            NSApplication.shared.terminate(nil)
            return true
        }
        return false
    }

    private func setupStatusItem(controller: AppController) {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            button.image = Self.makeMenuBarIcon()
            button.image?.isTemplate = true
            button.toolTip = "催AI — 按 \(settings.hotkeyPreset.displayLabel) 原地替你骂 AI"
            button.target = self
            button.action = #selector(togglePopover(_:))
        }
        statusItem = item

        let pop = NSPopover()
        pop.behavior = .transient
        pop.animates = true
        pop.appearance = NSAppearance(named: .darkAqua)
        pop.contentViewController = NSHostingController(rootView: PopoverView(controller: controller))
        popover = pop
    }

    private func setupHotkeys() {
        hotkeyManager.onPrimaryTrigger = { [weak self] in
            Task { @MainActor in
                await self?.handleHotkey(escalate: false)
            }
        }
        hotkeyManager.onEscalateTrigger = { [weak self] in
            Task { @MainActor in
                await self?.handleHotkey(escalate: true)
            }
        }
        hotkeyManager.register(preset: settings.hotkeyPreset)
        hotkeyManager.ensureActive()
    }

    @objc private func togglePopover(_ sender: Any?) {
        if let panel = floatingPanel, panel.isVisible {
            panel.orderOut(nil)
            return
        }
        guard let popover else {
            showFloatingPanel()
            return
        }
        if popover.isShown {
            popover.performClose(sender)
        } else {
            openPopoverOrFallback()
        }
    }

    private func openPopoverOrFallback() {
        refreshPermissionStatus(showFeedback: false)
        guard let popover,
              let button = statusItem?.button,
              let buttonWindow = button.window,
              buttonWindow.isVisible,
              buttonWindow.frame.width > 0 else {
            showFloatingPanel()
            return
        }

        NSApplication.shared.activate(ignoringOtherApps: true)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
    }

    private func showFloatingPanel() {
        refreshPermissionStatus(showFeedback: false)
        if let popover, popover.isShown {
            popover.performClose(nil)
        }

        guard let controller else { return }
        let panel: NSPanel
        if let existing = floatingPanel {
            panel = existing
        } else {
            let hosting = NSHostingController(rootView: PopoverView(controller: controller))
            let created = NSPanel(
                contentRect: NSRect(x: 0, y: 0, width: 364, height: 550),
                styleMask: [.titled, .closable, .utilityWindow],
                backing: .buffered,
                defer: false
            )
            created.title = "催AI"
            created.appearance = NSAppearance(named: .darkAqua)
            created.titlebarAppearsTransparent = true
            created.backgroundColor = NSColor(srgbRed: 0.08, green: 0.085, blue: 0.10, alpha: 1.0)
            created.isReleasedWhenClosed = false
            created.level = .floating
            created.collectionBehavior = [.moveToActiveSpace]
            created.contentViewController = hosting
            let fit = hosting.view.fittingSize
            if fit.width > 0 && fit.height > 0 {
                created.setContentSize(NSSize(width: max(364, fit.width), height: min(580, max(480, fit.height))))
            }
            floatingPanel = created
            panel = created
        }

        let targetScreen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
        if let frame = targetScreen?.visibleFrame {
            let size = panel.frame.size
            let x = frame.midX - size.width * 0.5
            let y = frame.midY - size.height * 0.5
            panel.setFrameOrigin(NSPoint(x: x, y: y))
        } else {
            panel.center()
        }

        NSApplication.shared.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }

    private func triggerTestVfx(level: IntensityLevel) {
        testVfxCombo = (testVfxCombo % 5) + 1
        let targetRect: CGRect
        if let panel = floatingPanel, panel.isVisible {
            let pf = panel.frame
            targetRect = CGRect(x: pf.minX + 18, y: pf.minY + 48, width: pf.width - 36, height: 78)
        } else if let popWindow = popover?.contentViewController?.view.window, popWindow.isVisible {
            let pf = popWindow.frame
            targetRect = CGRect(x: pf.minX + 18, y: pf.minY + 48, width: pf.width - 36, height: 78)
        } else {
            targetRect = TextBridge.focusedInputScreenRect()
        }

        let effectiveIntensity: VfxIntensity = settings.vfxIntensity == .off ? .brutal : settings.vfxIntensity
        let stamp = level.impactStamps.randomElement() ?? "暴击！"
        impactOverlay.fire(
            around: targetRect,
            level: level,
            intensity: effectiveIntensity,
            combo: testVfxCombo,
            stampText: stamp
        )
        if settings.soundEnabled {
            soundFX.play(level: level, combo: testVfxCombo)
        }
    }

    private func startPermissionPollingIfNeeded() {
        guard permissionTimer == nil else { return }
        permissionTimer = Timer.scheduledTimer(withTimeInterval: 2.5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refreshPermissionStatus(showFeedback: false)
            }
        }
    }

    private func refreshPermissionStatus(showFeedback: Bool) {
        let trusted = TextBridge.isAccessibilityTrusted(prompt: false)
        let previouslyTrusted = controller?.isAccessibilityTrusted ?? false
        if trusted != previouslyTrusted {
            controller?.isAccessibilityTrusted = trusted
        }

        if trusted {
            hotkeyManager.ensureActive()
            permissionTimer?.invalidate()
            permissionTimer = nil
            if !previouslyTrusted || showFeedback {
                hudOverlay.show(
                    title: "辅助功能已授权，随时开喷",
                    subtitle: "去任意 AI 输入框按 \(settings.hotkeyPreset.displayLabel) 试试"
                )
            }
        } else if showFeedback {
            hudOverlay.show(
                title: "仍未检测到辅助功能权限",
                subtitle: "请在系统设置中移除旧的「催AI」后重新添加并勾选",
                isWarning: true
            )
        }
    }

    private func handleHotkey(escalate: Bool) async {
        guard !isTransforming else { return }
        isTransforming = true
        defer { isTransforming = false }

        if !TextBridge.isAccessibilityTrusted(prompt: false) {
            if controller?.isAccessibilityTrusted != false {
                controller?.isAccessibilityTrusted = false
            }
            startPermissionPollingIfNeeded()
            hudOverlay.show(
                title: "需要重新授予辅助功能权限",
                subtitle: "双击「催AI.app」可打开面板查看引导",
                isWarning: true
            )
            return
        }

        let targetLevel: IntensityLevel = escalate ? settings.cycleLevel() : settings.level
        let baseProfile = settings.makeProfile(combo: 1)
        let llmConfig = settings.llmConfig
        let autoSend = settings.autoSend
        let inputRect = TextBridge.focusedInputScreenRect()

        var didReroll = false
        var usedLLM = false
        var comboCount = 1

        let outcome = await TextBridge.performTransform(
            transform: { [session] captured in
                let resolved = session.resolveInput(captured, requestedLevel: targetLevel, profile: baseProfile)
                didReroll = resolved.isReroll
                comboCount = resolved.combo

                var activeProfile = baseProfile
                activeProfile.comboCount = comboCount

                let rewritten: String
                if llmConfig.isConfigured,
                   !resolved.sourceText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                   let llmOutput = await LLMRewriter.rewrite(
                       raw: resolved.sourceText,
                       level: targetLevel,
                       config: llmConfig,
                       profile: activeProfile
                   ) {
                    rewritten = llmOutput
                    usedLLM = true
                } else {
                    rewritten = RewriteEngine.rewrite(
                        raw: resolved.sourceText,
                        level: targetLevel,
                        profile: activeProfile,
                        variantIndex: resolved.variantIndex
                    )
                }

                session.record(original: resolved.sourceText, rewritten: rewritten, level: targetLevel)
                return rewritten
            },
            autoSend: autoSend
        )

        switch outcome {
        case .missingPermission:
            if controller?.isAccessibilityTrusted != false {
                controller?.isAccessibilityTrusted = false
            }
            startPermissionPollingIfNeeded()
            hudOverlay.show(
                title: "需要重新授予辅助功能权限",
                subtitle: "双击「催AI.app」可打开面板查看引导",
                isWarning: true
            )

        case .copiedForTerminal:
            settings.recordTrigger(combo: comboCount)
            fireFeedbackVFX(around: inputRect, level: targetLevel, combo: comboCount)
            hudOverlay.show(
                title: "\(targetLevel.hudPrefix) · 已转译并复制",
                subtitle: "终端模式：直接按 ⌘V 粘贴"
            )

        case .replacedInPlace(let isEmptySeed, let sent):
            settings.recordTrigger(combo: comboCount)
            fireFeedbackVFX(around: inputRect, level: targetLevel, combo: comboCount)

            if settings.vfxIntensity == .off || escalate || sent || usedLLM {
                let title: String
                if escalate {
                    title = "\(targetLevel.hudPrefix) · 火力升级！"
                } else if didReroll {
                    title = comboCount >= 2 ? "\(targetLevel.hudPrefix) · COMBO ×\(comboCount)" : "\(targetLevel.hudPrefix) · 已换一句"
                } else if isEmptySeed {
                    title = "\(targetLevel.hudPrefix) · 直接开喷！"
                } else if sent {
                    title = "\(targetLevel.hudPrefix) · 已转译并发送"
                } else {
                    title = "\(targetLevel.hudPrefix) · 已替你骂好"
                }

                let subtitle: String? = usedLLM ? (sent ? "模型改写 · 已自动发送" : "模型改写 · 再按可换一句") : nil
                hudOverlay.show(title: title, subtitle: subtitle)
            }
        }
    }

    private func fireFeedbackVFX(around rect: CGRect, level: IntensityLevel, combo: Int) {
        let stamp = level.impactStamps.randomElement() ?? "暴击！"
        impactOverlay.fire(
            around: rect,
            level: level,
            intensity: settings.vfxIntensity,
            combo: combo,
            stampText: stamp
        )
        if settings.soundEnabled {
            soundFX.play(level: level, combo: combo)
        }
    }

    private static func makeMenuBarIcon() -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size, flipped: false) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.saveGState()
            ctx.setAllowsAntialiasing(true)
            ctx.setShouldAntialias(true)

            let path = CGMutablePath()
            path.move(to: CGPoint(x: 11.2, y: 16.4))
            path.addLine(to: CGPoint(x: 4.0, y: 8.6))
            path.addLine(to: CGPoint(x: 8.7, y: 8.6))
            path.addLine(to: CGPoint(x: 6.7, y: 1.6))
            path.addLine(to: CGPoint(x: 14.2, y: 9.7))
            path.addLine(to: CGPoint(x: 9.4, y: 9.7))
            path.closeSubpath()

            ctx.addPath(path)
            ctx.setFillColor(NSColor.black.cgColor)
            ctx.fillPath()
            ctx.restoreGState()
            return true
        }
        image.isTemplate = true
        return image
    }
}
