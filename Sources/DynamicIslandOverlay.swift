import AppKit
import CoreGraphics
import SwiftUI

private final class NotchPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    // Prevent macOS from pushing the top-docked Dynamic Island downward out of the menu-bar/notch area.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }
}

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

private struct NotchIslandShape: Shape {
    var topEarRadius: CGFloat
    var bottomCornerRadius: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(topEarRadius, bottomCornerRadius) }
        set {
            topEarRadius = newValue.first
            bottomCornerRadius = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        let rTop = min(topEarRadius, w * 0.18, h * 0.42)
        let rBot = min(bottomCornerRadius, max(2, (w - rTop * 2) * 0.45), max(2, h - rTop))

        var p = Path()
        // Flush flat top edge with outward-flaring concave top-left ear
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addQuadCurve(
            to: CGPoint(x: rect.minX + rTop, y: rect.minY + rTop),
            control: CGPoint(x: rect.minX + rTop, y: rect.minY)
        )
        // Left vertical edge down to bottom-left corner curve
        p.addLine(to: CGPoint(x: rect.minX + rTop, y: rect.maxY - rBot))
        p.addQuadCurve(
            to: CGPoint(x: rect.minX + rTop + rBot, y: rect.maxY),
            control: CGPoint(x: rect.minX + rTop, y: rect.maxY)
        )
        // Flat bottom edge across to bottom-right corner curve
        p.addLine(to: CGPoint(x: rect.maxX - rTop - rBot, y: rect.maxY))
        p.addQuadCurve(
            to: CGPoint(x: rect.maxX - rTop, y: rect.maxY - rBot),
            control: CGPoint(x: rect.maxX - rTop, y: rect.maxY)
        )
        // Right vertical edge up to outward-flaring concave top-right ear
        p.addLine(to: CGPoint(x: rect.maxX - rTop, y: rect.minY + rTop))
        p.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.minY),
            control: CGPoint(x: rect.maxX - rTop, y: rect.minY)
        )
        p.closeSubpath()
        return p
    }
}

@MainActor
public final class DynamicIslandOverlay {
    private static let shadowMarginX: CGFloat = 14
    private static let shadowMarginBottom: CGFloat = 16

    private let settings: AppSettings
    private let onExpandMainWindow: () -> Void
    private let model = DynamicIslandModel()

    private var panel: NSPanel?
    private var pulseWorkItem: DispatchWorkItem?
    private var screenObserver: NSObjectProtocol?
    private var spaceObserver: NSObjectProtocol?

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

        self.spaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isVisible else { return }
                self.repositionPanel(animated: false)
                self.panel?.orderFrontRegardless()
            }
        }
    }

    deinit {
        if let observer = screenObserver {
            NotificationCenter.default.removeObserver(observer)
        }
        if let observer = spaceObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
    }

    public func show() {
        if isVisible, let panel {
            repositionPanel(animated: false)
            panel.orderFrontRegardless()
            return
        }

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

        let created = NotchPanel(
            contentRect: NSRect(x: 0, y: 0, width: 390, height: 120),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        created.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.mainMenuWindow)) + 3)
        created.isOpaque = false
        created.backgroundColor = .clear
        // Disable AppKit rectangular window shadow to eliminate dark/gray corner artifacts.
        created.hasShadow = false
        created.ignoresMouseEvents = false
        created.hidesOnDeactivate = false
        created.collectionBehavior = [
            .canJoinAllSpaces,
            .fullScreenAuxiliary,
            .stationary,
            .ignoresCycle
        ]

        let rootView = DynamicIslandView(
            settings: settings,
            model: model,
            shadowMarginX: Self.shadowMarginX,
            shadowMarginBottom: Self.shadowMarginBottom,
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

    private func islandSize(hasNotch: Bool, notchHeight: CGFloat) -> NSSize {
        if model.isPulsing {
            return NSSize(width: 356, height: hasNotch ? 82 : 68)
        }
        if model.isHovering {
            return NSSize(width: 356, height: hasNotch ? 96 : 80)
        }
        if hasNotch {
            let alignedHeight = max(34, min(40, notchHeight))
            return NSSize(width: 348, height: alignedHeight)
        }
        return NSSize(width: 244, height: 30)
    }

    private func repositionPanel(animated: Bool) {
        guard let panel else { return }
        guard let screen = targetScreen() else { return }

        let notchHeight = screen.safeAreaInsets.top
        let hasNotch = notchHeight > 0
        if model.hasNotch != hasNotch {
            model.hasNotch = hasNotch
        }

        let coreSize = islandSize(hasNotch: hasNotch, notchHeight: notchHeight)
        let panelWidth = coreSize.width + Self.shadowMarginX * 2
        let panelHeight = coreSize.height + Self.shadowMarginBottom

        let screenFrame = screen.frame
        let x = screenFrame.midX - panelWidth * 0.5
        // Flush to the very top edge of the screen so the flat top and concave ears emerge from the bezel cleanly.
        let topAnchorY = screenFrame.maxY

        let targetFrame = NSRect(
            x: x,
            y: topAnchorY - panelHeight,
            width: panelWidth,
            height: panelHeight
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
    let shadowMarginX: CGFloat
    let shadowMarginBottom: CGFloat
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
        let isExpanded = model.isHovering || model.isPulsing
        let topEarRadius: CGFloat = isExpanded ? 14 : 10
        let bottomRadius: CGFloat = isExpanded ? 20 : 13
        let shape = NotchIslandShape(topEarRadius: topEarRadius, bottomCornerRadius: bottomRadius)

        ZStack {
            if model.isPulsing {
                pulsingContent(earInset: topEarRadius)
            } else if model.isHovering {
                expandedContent(earInset: topEarRadius)
            } else if model.hasNotch {
                notchCollapsedContent(earInset: topEarRadius)
            } else {
                floatingCollapsedContent(earInset: topEarRadius)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black, in: shape)
        .shadow(
            color: model.isPulsing ? accentColor.opacity(0.55) : Color.black.opacity(0.32),
            radius: model.isPulsing ? 10 : 8,
            x: 0,
            y: model.isPulsing ? 4 : 3
        )
        .contentShape(shape)
        .onHover { hovering in
            onHoverChanged(hovering)
        }
        .onTapGesture {
            onTap()
        }
        .padding(.leading, shadowMarginX)
        .padding(.trailing, shadowMarginX)
        .padding(.bottom, shadowMarginBottom)
    }

    // MARK: - Collapsed (Notch MacBook Wings)

    private func notchCollapsedContent(earInset: CGFloat) -> some View {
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
            .padding(.leading, earInset + 10)

            // Space aligned cleanly with physical MacBook camera notch
            Spacer()
                .frame(width: 186)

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
            .padding(.trailing, earInset + 10)
        }
    }

    // MARK: - Collapsed (Non-Notch Top-Docked Notch)

    private func floatingCollapsedContent(earInset: CGFloat) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "bolt.fill")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(accentColor)

            Text(settings.level.title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white.opacity(0.92))

            Text("·")
                .font(.system(size: 10.5, weight: .bold))
                .foregroundStyle(.white.opacity(0.35))

            Text("省 \(settings.savedMinutesToday) 分钟闷气")
                .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(Color(red: 1.0, green: 0.74, blue: 0.24))
        }
        .padding(.horizontal, earInset + 12)
    }

    // MARK: - Expanded on Hover

    private func expandedContent(earInset: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            if model.hasNotch {
                Spacer().frame(height: 18)
            }

            HStack(spacing: 7) {
                Image(systemName: "bolt.fill")
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundStyle(accentColor)

                Text("催AI · \(settings.level.title)")
                    .font(.system(size: 12.5, weight: .bold))
                    .foregroundStyle(.white)

                Spacer()

                Text("点击切换")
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
        .padding(.horizontal, earInset + 14)
        .padding(.vertical, 10)
    }

    // MARK: - Live Hotkey Pulse

    private func pulsingContent(earInset: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if model.hasNotch {
                Spacer().frame(height: 16)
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
        .padding(.horizontal, earInset + 14)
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
