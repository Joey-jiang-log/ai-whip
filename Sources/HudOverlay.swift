import AppKit
import SwiftUI

@MainActor
public final class HudOverlay {
    private var panel: NSPanel?
    private var hideWorkItem: DispatchWorkItem?

    public init() {}

    public func show(title: String, subtitle: String? = nil, isWarning: Bool = false) {
        hideWorkItem?.cancel()

        let panel = ensurePanel()
        let contentView = HudCapsuleView(title: title, subtitle: subtitle, isWarning: isWarning)
        let hosting = NSHostingView(rootView: contentView)
        hosting.translatesAutoresizingMaskIntoConstraints = false

        let fittingSize = hosting.fittingSize
        let width = max(210, min(460, fittingSize.width + 8))
        let height = max(44, fittingSize.height + 4)

        panel.setContentSize(NSSize(width: width, height: height))
        panel.contentView = hosting

        let screen = screenUnderMouse() ?? NSScreen.main
        if let frame = screen?.visibleFrame {
            let x = frame.midX - width * 0.5
            let y = frame.maxY - height - 22
            panel.setFrameOrigin(NSPoint(x: x, y: y))
        }

        panel.alphaValue = 0
        panel.orderFrontRegardless()

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.12
            panel.animator().alphaValue = 1
        }

        let duration: TimeInterval = isWarning ? 2.4 : 1.55
        let item = DispatchWorkItem { [weak self, weak panel] in
            guard let panel else { return }
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.25
                panel.animator().alphaValue = 0
            }, completionHandler: { [weak self, weak panel] in
                Task { @MainActor in
                    guard let self, let panel else { return }
                    if panel.alphaValue <= 0.01 {
                        panel.orderOut(nil)
                    }
                    _ = self
                }
            })
        }
        hideWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: item)
    }

    private func ensurePanel() -> NSPanel {
        if let existing = panel {
            return existing
        }

        let created = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 260, height: 52),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        created.level = .floating
        created.isOpaque = false
        created.backgroundColor = .clear
        created.ignoresMouseEvents = true
        created.hasShadow = true
        created.hidesOnDeactivate = false
        created.collectionBehavior = [
            .canJoinAllSpaces,
            .fullScreenAuxiliary,
            .transient,
            .ignoresCycle
        ]
        panel = created
        return created
    }

    private func screenUnderMouse() -> NSScreen? {
        let mouseLocation = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(mouseLocation, $0.frame, false) }
    }
}

private struct HudCapsuleView: View {
    let title: String
    let subtitle: String?
    let isWarning: Bool

    var body: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(isWarning ? Color.orange : Color(red: 0.98, green: 0.36, blue: 0.24))
                .frame(width: 9, height: 9)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(
            Capsule(style: .continuous)
                .fill(.ultraThinMaterial)
        )
        .overlay(
            Capsule(style: .continuous)
                .strokeBorder(
                    isWarning ? Color.orange.opacity(0.45) : Color.primary.opacity(0.14),
                    lineWidth: 1
                )
        )
        .fixedSize()
    }
}
