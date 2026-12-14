import AppKit
import SwiftUI

@MainActor
final class DynamicIslandModel: ObservableObject {
    @Published var isHovering: Bool = false
    @Published var isPulsing: Bool = false
    @Published var pulseDeltaMinutes: Int = 2
    @Published var pulseTotalMinutes: Int = 0
    @Published var pulseCombo: Int = 1
    @Published var pulseLevel: IntensityLevel = .sharp
    @Published var hasNotch: Bool = false
}

@MainActor
public final class DynamicIslandOverlay {
    private let settings: AppSettings
    private let onExpandMainWindow: () -> Void
    private let model = DynamicIslandModel()

    private var panel: NSPanel?
    private var pulseWorkItem: DispatchWorkItem?
    private var screenObserver: NSObjectProtocol?

    public private(set) var isVisible: Bool = false

    public init(settings: AppSettings, onExpandMainWindow: @escaping () -> Void) {
        self.settings = settings
        self.onExpandMainWindow = onExpandMainWindow

        self.screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isVisible else { return }
                self.repositionPanel(animated: false)
            }
        }
    }

    deinit {
        if let observer = screenObserver {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    public func show() {
        let panel = ensurePanel()
        isVisible = true
        repositionPanel(animated: false)
        panel.alphaValue = 0
        panel.orderFrontRegardless()

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.18
            panel.animator().alphaValue = 1.0
        }
    }

    public func hide() {
        pulseWorkItem?.cancel()
        pulseWorkItem = nil
        model.isHovering = false
        model.isPulsing = false
        isVisible = false
        panel?.orderOut(nil)
    }

    public func pulse(deltaMinutes: Int, totalMinutes: Int, combo: Int, level: IntensityLevel) {
        guard isVisible else { return }
        pulseWorkItem?.cancel()

        model.pulseDeltaMinutes = deltaMinutes
        model.pulseTotalMinutes = totalMinutes
        model.pulseCombo = combo
        model.pulseLevel = level
        model.isPulsing = true
        repositionPanel(animated: true)

        let item = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.model.isPulsing = false
            self.repositionPanel(animated: true)
            self.pulseWorkItem = nil
        }
        pulseWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.9, execute: item)
    }

    private func ensurePanel() -> NSPanel {
        if let existing = panel {
            return existing
        }

        let created = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 344, height: 88),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        created.level = .statusBar
        created.isOpaque = false
        created.backgroundColor = .clear
        created.hasShadow = true
        created.ignoresMouseEvents = false
        created.hidesOnDeactivate = false
        created.collectionBehavior = [
            .canJoinAllSpaces,
            .fullScreenAuxiliary,
            .ignoresCycle
        ]

        let rootView = DynamicIslandView(
            settings: settings,
            model: model,
            onHoverChanged: { [weak self] hovering in
                guard let self, self.isVisible else { return }
                self.model.isHovering = hovering
                self.repositionPanel(animated: true)
            },
            onTap: { [weak self] in
                self?.onExpandMainWindow()
            }
        )
        let hosting = NSHostingView(rootView: rootView)
        hosting.wantsLayer = true
        hosting.layer?.backgroundColor = NSColor.clear.cgColor
        created.contentView = hosting
        panel = created
        return created
    }

    private func targetScreen() -> NSScreen? {
        let mouse = NSEvent.mouseLocation
        return NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.main
    }

    private func currentSize(hasNotch: Bool) -> NSSize {
        if model.isPulsing {
            return NSSize(width: 344, height: hasNotch ? 80 : 74)
        }
        if model.isHovering {
            return NSSize(width: 344, height: hasNotch ? 92 : 86)
        }
        if hasNotch {
            return NSSize(width: 332, height: 34)
        }
        return NSSize(width: 232, height: 32)
    }

    private func repositionPanel(animated: Bool) {
        guard let panel else { return }
        guard let screen = targetScreen() else { return }

        let hasNotch = screen.safeAreaInsets.top > 0
        if model.hasNotch != hasNotch {
            model.hasNotch = hasNotch
        }

        let size = currentSize(hasNotch: hasNotch)
        let screenFrame = screen.frame
        let x = screenFrame.midX - size.width * 0.5
        let topAnchorY: CGFloat
        if hasNotch {
            topAnchorY = screenFrame.maxY
        } else {
            let menuBarBottom = screen.visibleFrame.maxY
            topAnchorY = min(screenFrame.maxY - 4, menuBarBottom - 4)
        }

        let targetFrame = NSRect(
            x: x,
            y: topAnchorY - size.height,
            width: size.width,
            height: size.height
        )

        if animated {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.20
                ctx.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                panel.animator().setFrame(targetFrame, display: true)
            }
        } else {
            panel.setFrame(targetFrame, display: true)
        }
    }
}

private struct DynamicIslandView: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var model: DynamicIslandModel
    let onHoverChanged: (Bool) -> Void
    let onTap: () -> Void

    private var activeLevel: IntensityLevel {
        model.isPulsing ? model.pulseLevel : settings.level
    }

    private var accentColor: Color {
        let hex = activeLevel.accentHex
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        return Color(red: r, green: g, blue: b)
    }

    var body: some View {
        let notchFlush = model.hasNotch && !model.isHovering && !model.isPulsing
        let shape = UnevenRoundedRectangle(
            topLeadingRadius: notchFlush ? 0 : 18,
            bottomLeadingRadius: 18,
            bottomTrailingRadius: 18,
            topTrailingRadius: notchFlush ? 0 : 18,
            style: .continuous
        )

        ZStack {
            if model.isPulsing {
                pulsingContent
            } else if model.isHovering {
                expandedContent
            } else if model.hasNotch {
                notchCollapsedContent
            } else {
                floatingCollapsedContent
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(red: 0.039, green: 0.039, blue: 0.051), in: shape)
        .overlay(
            shape.strokeBorder(
                model.isPulsing ? accentColor.opacity(0.85) : Color.white.opacity(0.14),
                lineWidth: model.isPulsing ? 1.2 : 0.8
            )
        )
        .shadow(
            color: model.isPulsing ? accentColor.opacity(0.45) : Color.black.opacity(0.45),
            radius: model.isPulsing ? 12 : 8,
            x: 0,
            y: 3
        )
        .contentShape(shape)
        .onHover { hovering in
            onHoverChanged(hovering)
        }
        .onTapGesture {
            onTap()
        }
    }

    // MARK: - Collapsed (Notch MacBook Wings)

    private var notchCollapsedContent: some View {
        HStack(spacing: 0) {
            HStack(spacing: 4) {
                Image(systemName: "bolt.fill")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(accentColor)
                Text(shortTierLabel(settings.level))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.92))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 12)

            // Space aligned cleanly with physical MacBook camera notch
            Spacer()
                .frame(width: 188)

            HStack(spacing: 3) {
                Text("省")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.white.opacity(0.55))
                Text("\(settings.savedMinutesToday)m")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Color(red: 1.0, green: 0.74, blue: 0.24))
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.trailing, 12)
        }
    }

    // MARK: - Collapsed (Non-Notch Pill)

    private var floatingCollapsedContent: some View {
        HStack(spacing: 7) {
            Image(systemName: "bolt.fill")
                .font(.system(size: 10.5, weight: .bold))
                .foregroundStyle(accentColor)

            Text(settings.level.title)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.white.opacity(0.92))

            Text("·")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(.white.opacity(0.35))

            Text("省 \(settings.savedMinutesToday) 分钟闷气")
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(Color(red: 1.0, green: 0.74, blue: 0.24))
        }
        .padding(.horizontal, 14)
    }

    // MARK: - Expanded on Hover

    private var expandedContent: some View {
        VStack(alignment: .leading, spacing: 8) {
            if model.hasNotch {
                Spacer().frame(height: 12)
            }

            HStack(spacing: 7) {
                Image(systemName: "bolt.fill")
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundStyle(accentColor)

                Text("催AI · \(settings.level.title)")
                    .font(.system(size: 12.5, weight: .bold))
                    .foregroundStyle(.white)

                Spacer()

                Text("点击展开")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.45))
            }

            HStack(spacing: 10) {
                HStack(spacing: 4) {
                    Text("今日出气")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.white.opacity(0.55))
                    Text("\(settings.todayCount) 次")
                        .font(.system(size: 11.5, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(accentColor)
                }

                Text("·")
                    .foregroundStyle(.white.opacity(0.28))

                HStack(spacing: 4) {
                    Text("已省")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.white.opacity(0.55))
                    Text("\(settings.savedMinutesToday) 分钟闷气")
                        .font(.system(size: 11.5, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(Color(red: 1.0, green: 0.74, blue: 0.24))
                }

                if settings.maxComboToday >= 2 {
                    Spacer(minLength: 0)
                    Text("×\(settings.maxComboToday)")
                        .font(.system(size: 10.5, weight: .heavy, design: .rounded))
                        .foregroundStyle(Color.pink)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
    }

    // MARK: - Live Hotkey Pulse

    private var pulsingContent: some View {
        VStack(alignment: .leading, spacing: 6) {
            if model.hasNotch {
                Spacer().frame(height: 10)
            }

            HStack(spacing: 7) {
                Image(systemName: "flame.fill")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(accentColor)

                Text("+\(model.pulseDeltaMinutes) 分钟闷气已省 · 累计 \(model.pulseTotalMinutes) 分钟")
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white)

                Spacer(minLength: 4)

                if model.pulseCombo >= 2 {
                    Text("COMBO ×\(model.pulseCombo)")
                        .font(.system(size: 10, weight: .black, design: .rounded))
                        .foregroundStyle(Color.black)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2.5)
                        .background(Color(red: 1.0, green: 0.74, blue: 0.24), in: Capsule())
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private func shortTierLabel(_ level: IntensityLevel) -> String {
        switch level {
        case .firm: return "甲方"
        case .sharp: return "监工"
        case .furious: return "老哥"
        case .pua: return "PUA"
        case .berserk: return "屠夫"
        }
    }
}
