import AppKit
import CoreGraphics
import Foundation
import SwiftUI

@main
enum AiWhipApp {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        let delegate = AppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) {
            app.run()
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private static let showPanelNotification = Notification.Name("com.aiwhip.desktop.showPanel")

    private let settings = AppSettings()
    private let session = RewriteSession()
    private let hotkeyManager = HotkeyManager()
    private let hudOverlay = HudOverlay()
    private let impactOverlay = ImpactOverlay()
    private let soundFX = SoundFX()

    private var statusItem: NSStatusItem?
    private var mainWindow: NSWindow?
    private var dynamicIsland: DynamicIslandOverlay?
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
            onDynamicIslandToggled: { [weak self] enabled in
                guard let self else { return }
                if enabled {
                    if self.mainWindow?.isVisible != true {
                        self.dynamicIsland?.show()
                    }
                } else {
                    self.dynamicIsland?.hide()
                }
            },
            onQuit: {
                NSApplication.shared.terminate(nil)
            }
        )
        self.controller = controller
        self.dynamicIsland = DynamicIslandOverlay(
            settings: settings,
            onExpandMainWindow: { [weak self] in
                self?.showMainWindow()
            }
        )

        distributedObserver = DistributedNotificationCenter.default().addObserver(
            forName: Self.showPanelNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.showMainWindow()
            }
        }

        setupMainMenu()
        setupStatusItem()
        setupHotkeys()
        showMainWindow()

        if !trusted {
            startPermissionPollingIfNeeded()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showMainWindow()
        return true
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        sender.orderOut(nil)
        if settings.dynamicIslandEnabled {
            dynamicIsland?.show()
        }
        return false
    }

    func windowDidMiniaturize(_ notification: Notification) {
        if settings.dynamicIslandEnabled {
            dynamicIsland?.show()
        }
    }

    func applicationDidHide(_ notification: Notification) {
        if settings.dynamicIslandEnabled {
            dynamicIsland?.show()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        permissionTimer?.invalidate()
        dynamicIsland?.hide()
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

    private func setupMainMenu() {
        let mainMenu = NSMenu()

        // App menu
        let appMenuItem = NSMenuItem()
        mainMenu.addItem(appMenuItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "打开主面板", action: #selector(menuShowWindow), keyEquivalent: "o")
        appMenu.addItem(NSMenuItem.separator())
        appMenu.addItem(withTitle: "隐藏 催AI", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(NSMenuItem.separator())
        appMenu.addItem(withTitle: "退出 催AI", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenuItem.submenu = appMenu

        // Edit menu (enables native Cmd+C/V/X/A/Z inside SwiftUI TextFields and TextEditors)
        let editMenuItem = NSMenuItem()
        mainMenu.addItem(editMenuItem)
        let editMenu = NSMenu(title: "编辑")
        editMenu.addItem(withTitle: "撤销", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "重做", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(NSMenuItem.separator())
        editMenu.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "拷贝", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu

        // Window menu
        let windowMenuItem = NSMenuItem()
        mainMenu.addItem(windowMenuItem)
        let windowMenu = NSMenu(title: "窗口")
        windowMenu.addItem(withTitle: "收起窗口", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowMenu.addItem(withTitle: "最小化", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenuItem.submenu = windowMenu

        NSApplication.shared.mainMenu = mainMenu
    }

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            button.image = Self.makeMenuBarIcon()
            button.image?.isTemplate = true
            button.toolTip = "催AI — 按 \(settings.hotkeyPreset.displayLabel) 原地替你骂 AI"
            button.target = self
            button.action = #selector(toggleMainWindow(_:))
        }
        statusItem = item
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

    @objc private func menuShowWindow() {
        showMainWindow()
    }

    @objc private func toggleMainWindow(_ sender: Any?) {
        if let win = mainWindow, win.isVisible, win.isKeyWindow {
            win.orderOut(nil)
            if settings.dynamicIslandEnabled {
                dynamicIsland?.show()
            }
        } else {
            showMainWindow()
        }
    }

    private func showMainWindow() {
        dynamicIsland?.hide()
        refreshPermissionStatus(showFeedback: false)
        guard let controller else { return }

        let window: NSWindow
        if let existing = mainWindow {
            window = existing
        } else {
            let hosting = NSHostingController(rootView: PopoverView(controller: controller))
            let created = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 368, height: 420),
                styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
                backing: .buffered,
                defer: false
            )
            created.title = "催AI"
            created.titleVisibility = .hidden
            created.titlebarAppearsTransparent = true
            created.isMovableByWindowBackground = true
            created.appearance = NSAppearance(named: .darkAqua)
            created.backgroundColor = NSColor(srgbRed: 0.067, green: 0.071, blue: 0.086, alpha: 1.0)
            created.isReleasedWhenClosed = false
            created.collectionBehavior = [.moveToActiveSpace]
            created.delegate = self
            created.contentViewController = hosting
            created.setContentSize(NSSize(width: 368, height: 420))
            created.center()
            mainWindow = created
            window = created
        }

        if window.isMiniaturized {
            window.deminiaturize(nil)
        }
        NSApplication.shared.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    private func triggerTestVfx(level: IntensityLevel) {
        testVfxCombo = (testVfxCombo % 5) + 1
        let targetRect: CGRect
        if let win = mainWindow, win.isVisible {
            let wf = win.frame
            targetRect = CGRect(x: wf.minX + 18, y: wf.minY + 46, width: wf.width - 36, height: 86)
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
                subtitle: "点击程序坞「催AI」图标打开窗口查看引导",
                isWarning: true
            )
            return
        }

        let frontContext = TextBridge.frontmostAppContext()
        guard AIContextDetector.isAllowed(
            context: frontContext,
            onlyInAITools: settings.onlyInAITools,
            customKeywordsRaw: settings.customAllowedApps
        ) else {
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
                subtitle: "点击程序坞「催AI」图标打开窗口查看引导",
                isWarning: true
            )

        case .copiedForTerminal:
            settings.recordTrigger(combo: comboCount)
            fireFeedbackVFX(around: inputRect, level: targetLevel, combo: comboCount)
            dynamicIsland?.pulse(
                deltaMinutes: 2,
                totalMinutes: settings.savedMinutesToday,
                combo: comboCount,
                level: targetLevel
            )
            hudOverlay.show(
                title: "\(targetLevel.hudPrefix) · 已转译并复制",
                subtitle: "终端模式：直接按 ⌘V 粘贴"
            )

        case .replacedInPlace(let isEmptySeed, let sent):
            settings.recordTrigger(combo: comboCount)
            let finalRect: CGRect
            if !sent {
                try? await Task.sleep(nanoseconds: 45_000_000)
                finalRect = TextBridge.focusedInputScreenRect()
            } else {
                finalRect = inputRect
            }
            fireFeedbackVFX(around: finalRect, level: targetLevel, combo: comboCount)
            dynamicIsland?.pulse(
                deltaMinutes: 2,
                totalMinutes: settings.savedMinutesToday,
                combo: comboCount,
                level: targetLevel
            )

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
