import AppKit
import CoreGraphics
import QuartzCore
import SwiftUI

@MainActor
public final class ImpactOverlay {
    private var panel: NSPanel?
    private var cleanupWorkItem: DispatchWorkItem?

    public init() {}

    public func fire(
        around targetRect: CGRect,
        level: IntensityLevel,
        intensity: VfxIntensity,
        combo: Int,
        stampText: String
    ) {
        guard intensity != .off else { return }

        cleanupWorkItem?.cancel()
        cleanupWorkItem = nil

        let marginX: CGFloat = 128
        let marginY: CGFloat = 116
        let screen = screenContaining(targetRect) ?? NSScreen.main
        let screenFrame = screen?.frame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)

        var overlayFrame = targetRect.insetBy(dx: -marginX, dy: -marginY)
        overlayFrame = overlayFrame.intersection(screenFrame)
        if overlayFrame.isNull || overlayFrame.width < 120 || overlayFrame.height < 90 {
            overlayFrame = CGRect(
                x: screenFrame.midX - 320,
                y: screenFrame.midY - 120,
                width: 640,
                height: 240
            )
        }

        let localTarget = CGRect(
            x: targetRect.minX - overlayFrame.minX,
            y: targetRect.minY - overlayFrame.minY,
            width: targetRect.width,
            height: targetRect.height
        )

        let panel = ensurePanel()
        panel.setFrame(overlayFrame, display: true)

        let hostView = NSView(frame: NSRect(origin: .zero, size: overlayFrame.size))
        hostView.wantsLayer = true
        hostView.layer?.masksToBounds = false
        panel.contentView = hostView
        panel.alphaValue = 1.0
        panel.orderFrontRegardless()

        if let rootLayer = hostView.layer {
            buildAnimations(
                on: rootLayer,
                hostView: hostView,
                localTarget: localTarget,
                level: level,
                intensity: intensity,
                combo: combo,
                stampText: stampText
            )
        }

        let cleanupDelay: TimeInterval = (intensity == .brutal) ? 1.05 : 0.72
        let workItem = DispatchWorkItem { [weak self, weak panel] in
            guard let self, let panel else { return }
            panel.orderOut(nil)
            panel.contentView = nil
            self.cleanupWorkItem = nil
        }
        cleanupWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + cleanupDelay, execute: workItem)
    }

    private func ensurePanel() -> NSPanel {
        if let existing = panel {
            return existing
        }
        let created = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 200),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        created.level = .screenSaver
        created.isOpaque = false
        created.backgroundColor = .clear
        created.ignoresMouseEvents = true
        created.hasShadow = false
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

    private func screenContaining(_ rect: CGRect) -> NSScreen? {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        return NSScreen.screens.first(where: { NSMouseInRect(center, $0.frame, false) })
            ?? NSScreen.screens.first(where: { $0.frame.intersects(rect) })
    }

    private func buildAnimations(
        on rootLayer: CALayer,
        hostView: NSView,
        localTarget: CGRect,
        level: IntensityLevel,
        intensity: VfxIntensity,
        combo: Int,
        stampText: String
    ) {
        let accent = nsColor(hex: level.accentHex)
        let hotGold = NSColor(srgbRed: 1.0, green: 0.80, blue: 0.28, alpha: 1.0)
        let isBrutal = (intensity == .brutal)

        // 1. Molten border flash around the input box
        let cornerRadius = min(22, max(12, localTarget.height * 0.22))
        let borderPath = CGPath(
            roundedRect: localTarget,
            cornerWidth: cornerRadius,
            cornerHeight: cornerRadius,
            transform: nil
        )

        let borderLayer = CAShapeLayer()
        borderLayer.path = borderPath
        borderLayer.fillColor = accent.withAlphaComponent(isBrutal ? 0.14 : 0.08).cgColor
        borderLayer.strokeColor = accent.cgColor
        borderLayer.lineWidth = isBrutal ? 3.2 : 2.2
        borderLayer.shadowColor = accent.cgColor
        borderLayer.shadowOpacity = 0.95
        borderLayer.shadowRadius = isBrutal ? 14 : 8
        borderLayer.shadowOffset = .zero
        borderLayer.opacity = 0
        rootLayer.addSublayer(borderLayer)

        let borderFade = CAKeyframeAnimation(keyPath: "opacity")
        borderFade.values = [0.0, 1.0, 0.85, 0.0]
        borderFade.keyTimes = [0.0, 0.10, 0.45, 1.0]
        borderFade.duration = isBrutal ? 0.56 : 0.40
        borderFade.isRemovedOnCompletion = false
        borderFade.fillMode = .forwards
        borderLayer.add(borderFade, forKey: "borderFade")

        let strokeFlash = CAKeyframeAnimation(keyPath: "strokeColor")
        strokeFlash.values = [NSColor.white.cgColor, accent.cgColor, hotGold.cgColor, accent.cgColor]
        strokeFlash.keyTimes = [0.0, 0.25, 0.55, 1.0]
        strokeFlash.duration = isBrutal ? 0.48 : 0.34
        borderLayer.add(strokeFlash, forKey: "strokeFlash")

        // 2. Expanding shockwave ring
        let shockLayer = CAShapeLayer()
        shockLayer.frame = localTarget
        shockLayer.path = CGPath(
            roundedRect: CGRect(origin: .zero, size: localTarget.size),
            cornerWidth: cornerRadius,
            cornerHeight: cornerRadius,
            transform: nil
        )
        shockLayer.fillColor = nil
        shockLayer.strokeColor = hotGold.withAlphaComponent(0.95).cgColor
        shockLayer.lineWidth = isBrutal ? 2.6 : 1.8
        shockLayer.opacity = 0
        rootLayer.addSublayer(shockLayer)

        let sx = CABasicAnimation(keyPath: "transform.scale.x")
        sx.fromValue = 0.98
        sx.toValue = isBrutal ? 1.09 : 1.05
        let sy = CABasicAnimation(keyPath: "transform.scale.y")
        sy.fromValue = 0.96
        sy.toValue = isBrutal ? 1.44 : 1.24
        let shockFade = CAKeyframeAnimation(keyPath: "opacity")
        shockFade.values = [0.0, 0.95, 0.0]
        shockFade.keyTimes = [0.0, 0.12, 1.0]

        let shockGroup = CAAnimationGroup()
        shockGroup.animations = [sx, sy, shockFade]
        shockGroup.duration = isBrutal ? 0.44 : 0.32
        shockGroup.timingFunction = CAMediaTimingFunction(name: .easeOut)
        shockGroup.isRemovedOnCompletion = false
        shockGroup.fillMode = .forwards
        shockLayer.add(shockGroup, forKey: "shockwave")

        // 3. Diagonal violent lightning / whip slash across input box
        let slashDelay: CFTimeInterval = 0.0
        addSlash(
            to: rootLayer,
            in: localTarget,
            reverseDiagonal: false,
            accent: accent,
            delay: slashDelay,
            isBrutal: isBrutal
        )

        if isBrutal && (level == .furious || level == .berserk || combo >= 3) {
            addSlash(
                to: rootLayer,
                in: localTarget,
                reverseDiagonal: true,
                accent: hotGold,
                delay: 0.06,
                isBrutal: true
            )
        }

        // 4. Ember particle burst (CAEmitterLayer)
        if isBrutal {
            addEmberBurst(to: rootLayer, localTarget: localTarget, accent: accent, hotGold: hotGold, combo: combo)
        }

        // 5. Arcade impact stamp + COMBO pill
        addImpactStamp(
            to: hostView,
            rootLayer: rootLayer,
            localTarget: localTarget,
            stampText: stampText,
            combo: combo,
            accent: accent,
            hotGold: hotGold,
            isBrutal: isBrutal
        )
    }

    private func addSlash(
        to rootLayer: CALayer,
        in rect: CGRect,
        reverseDiagonal: Bool,
        accent: NSColor,
        delay: CFTimeInterval,
        isBrutal: Bool
    ) {
        let start: CGPoint
        let end: CGPoint
        if reverseDiagonal {
            start = CGPoint(x: rect.maxX + 18, y: rect.maxY + 12)
            end = CGPoint(x: rect.minX - 18, y: rect.minY - 12)
        } else {
            start = CGPoint(x: rect.minX - 20, y: rect.minY - 10)
            end = CGPoint(x: rect.maxX + 20, y: rect.maxY + 12)
        }

        let boltPath = jaggedSlashPath(from: start, to: end, amplitude: isBrutal ? 11 : 7)

        let glowLayer = CAShapeLayer()
        glowLayer.path = boltPath
        glowLayer.fillColor = nil
        glowLayer.strokeColor = accent.cgColor
        glowLayer.lineWidth = isBrutal ? 8.5 : 5.5
        glowLayer.lineCap = .round
        glowLayer.lineJoin = .round
        glowLayer.shadowColor = accent.cgColor
        glowLayer.shadowOpacity = 1.0
        glowLayer.shadowRadius = 12
        glowLayer.shadowOffset = .zero
        glowLayer.strokeEnd = 0
        glowLayer.opacity = 0
        rootLayer.addSublayer(glowLayer)

        let coreLayer = CAShapeLayer()
        coreLayer.path = boltPath
        coreLayer.fillColor = nil
        coreLayer.strokeColor = NSColor.white.cgColor
        coreLayer.lineWidth = isBrutal ? 2.6 : 2.0
        coreLayer.lineCap = .round
        coreLayer.lineJoin = .round
        coreLayer.strokeEnd = 0
        coreLayer.opacity = 0
        rootLayer.addSublayer(coreLayer)

        let begin = CACurrentMediaTime() + delay

        for layer in [glowLayer, coreLayer] {
            let drawAnim = CABasicAnimation(keyPath: "strokeEnd")
            drawAnim.fromValue = 0.0
            drawAnim.toValue = 1.0
            drawAnim.duration = 0.13
            drawAnim.beginTime = begin
            drawAnim.timingFunction = CAMediaTimingFunction(name: .easeOut)
            drawAnim.isRemovedOnCompletion = false
            drawAnim.fillMode = .forwards
            layer.add(drawAnim, forKey: "draw")

            let fadeAnim = CAKeyframeAnimation(keyPath: "opacity")
            fadeAnim.values = [0.0, 1.0, 1.0, 0.0]
            fadeAnim.keyTimes = [0.0, 0.08, 0.45, 1.0]
            fadeAnim.duration = 0.36
            fadeAnim.beginTime = begin
            fadeAnim.isRemovedOnCompletion = false
            fadeAnim.fillMode = .forwards
            layer.add(fadeAnim, forKey: "fade")
        }
    }

    private func jaggedSlashPath(from start: CGPoint, to end: CGPoint, amplitude: CGFloat) -> CGPath {
        let path = CGMutablePath()
        path.move(to: start)
        let segments = 7
        let dx = end.x - start.x
        let dy = end.y - start.y
        let length = max(1, hypot(dx, dy))
        let nx = -dy / length
        let ny = dx / length

        for i in 1..<segments {
            let t = CGFloat(i) / CGFloat(segments)
            let jitter = (i % 2 == 0 ? 1.0 : -1.0) * amplitude * CGFloat.random(in: 0.45...1.05)
            let px = start.x + dx * t + nx * jitter
            let py = start.y + dy * t + ny * jitter
            path.addLine(to: CGPoint(x: px, y: py))
        }
        path.addLine(to: end)
        return path
    }

    private func addEmberBurst(
        to rootLayer: CALayer,
        localTarget: CGRect,
        accent: NSColor,
        hotGold: NSColor,
        combo: Int
    ) {
        let emitter = CAEmitterLayer()
        emitter.emitterPosition = CGPoint(x: localTarget.midX, y: localTarget.midY)
        emitter.emitterSize = CGSize(width: localTarget.width * 0.88, height: max(18, localTarget.height * 0.72))
        emitter.emitterShape = .rectangle
        emitter.emitterMode = .outline
        emitter.renderMode = .additive

        let sparkImg = makeSparkImage()

        let hotCell = CAEmitterCell()
        hotCell.contents = sparkImg
        hotCell.birthRate = combo >= 3 ? 280 : 190
        hotCell.lifetime = 0.58
        hotCell.lifetimeRange = 0.22
        hotCell.velocity = 230
        hotCell.velocityRange = 140
        hotCell.emissionRange = .pi * 2
        hotCell.yAcceleration = -240
        hotCell.scale = 0.34
        hotCell.scaleRange = 0.20
        hotCell.scaleSpeed = -0.36
        hotCell.alphaSpeed = -1.55
        hotCell.color = hotGold.cgColor

        let emberCell = CAEmitterCell()
        emberCell.contents = sparkImg
        emberCell.birthRate = combo >= 3 ? 220 : 150
        emberCell.lifetime = 0.70
        emberCell.lifetimeRange = 0.24
        emberCell.velocity = 175
        emberCell.velocityRange = 110
        emberCell.emissionRange = .pi * 2
        emberCell.yAcceleration = -190
        emberCell.scale = 0.28
        emberCell.scaleRange = 0.16
        emberCell.scaleSpeed = -0.25
        emberCell.alphaSpeed = -1.25
        emberCell.color = accent.cgColor

        emitter.emitterCells = [hotCell, emberCell]
        rootLayer.addSublayer(emitter)

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) { [weak emitter] in
            emitter?.birthRate = 0
        }
    }

    private func addImpactStamp(
        to hostView: NSView,
        rootLayer: CALayer,
        localTarget: CGRect,
        stampText: String,
        combo: Int,
        accent: NSColor,
        hotGold: NSColor,
        isBrutal: Bool
    ) {
        let badgeView = ImpactStampBadgeView(
            stampText: stampText,
            combo: combo,
            accent: Color(nsColor: accent),
            hotGold: Color(nsColor: hotGold)
        )
        let hosting = NSHostingView(rootView: badgeView)
        hosting.wantsLayer = true
        hosting.layer?.backgroundColor = NSColor.clear.cgColor
        let size = hosting.fittingSize

        let desiredY = localTarget.maxY + 8
        let y: CGFloat
        if desiredY + size.height <= rootLayer.bounds.height - 4 {
            y = desiredY
        } else {
            y = max(4, localTarget.minY - size.height - 6)
        }
        let x = min(
            max(8, localTarget.midX - size.width * 0.5),
            max(8, rootLayer.bounds.width - size.width - 8)
        )

        hosting.frame = NSRect(x: x, y: y, width: size.width, height: size.height)
        hostView.addSubview(hosting)
        hosting.layoutSubtreeIfNeeded()
        guard let badgeLayer = hosting.layer else { return }
        badgeLayer.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        badgeLayer.position = CGPoint(x: x + size.width * 0.5, y: y + size.height * 0.5)
        badgeLayer.opacity = 0

        let scale = CAKeyframeAnimation(keyPath: "transform.scale")
        scale.values = [0.42, isBrutal ? 1.18 : 1.08, 0.98, 1.0]
        scale.keyTimes = [0.0, 0.20, 0.34, 0.45]

        let tilt = CABasicAnimation(keyPath: "transform.rotation.z")
        tilt.fromValue = -0.06
        tilt.toValue = -0.02

        let drift = CABasicAnimation(keyPath: "position.y")
        drift.fromValue = badgeLayer.position.y
        drift.toValue = badgeLayer.position.y + (isBrutal ? 22 : 14)

        let opacity = CAKeyframeAnimation(keyPath: "opacity")
        opacity.values = [0.0, 1.0, 1.0, 0.0]
        opacity.keyTimes = [0.0, 0.12, 0.68, 1.0]

        let group = CAAnimationGroup()
        group.animations = [scale, tilt, drift, opacity]
        group.duration = isBrutal ? 0.96 : 0.68
        group.timingFunction = CAMediaTimingFunction(name: .easeOut)
        group.isRemovedOnCompletion = false
        group.fillMode = .forwards
        badgeLayer.add(group, forKey: "impactStamp")
    }

    private func makeSparkImage() -> CGImage? {
        let size = 32
        let cs = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: size,
            height: size,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }
        let colors = [
            CGColor(colorSpace: cs, components: [1.0, 1.0, 1.0, 1.0])!,
            CGColor(colorSpace: cs, components: [1.0, 0.85, 0.35, 0.85])!,
            CGColor(colorSpace: cs, components: [1.0, 0.35, 0.10, 0.0])!
        ] as CFArray
        if let grad = CGGradient(colorsSpace: cs, colors: colors, locations: [0.0, 0.35, 1.0]) {
            let center = CGPoint(x: 16, y: 16)
            ctx.drawRadialGradient(grad, startCenter: center, startRadius: 0, endCenter: center, endRadius: 16, options: [])
        }
        return ctx.makeImage()
    }

    private func nsColor(hex: UInt32) -> NSColor {
        let r = CGFloat((hex >> 16) & 0xFF) / 255.0
        let g = CGFloat((hex >> 8) & 0xFF) / 255.0
        let b = CGFloat(hex & 0xFF) / 255.0
        return NSColor(srgbRed: r, green: g, blue: b, alpha: 1.0)
    }
}

private struct ImpactStampBadgeView: View {
    let stampText: String
    let combo: Int
    let accent: Color
    let hotGold: Color

    var body: some View {
        HStack(spacing: 6) {
            Text(stampText)
                .font(.system(size: 13.5, weight: .black))
                .foregroundStyle(.white)
                .padding(.horizontal, 11)
                .padding(.vertical, 5)
                .background(
                    LinearGradient(
                        colors: [accent, Color(red: 0.72, green: 0.06, blue: 0.14)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    in: Capsule()
                )
                .overlay(
                    Capsule()
                        .strokeBorder(Color.white.opacity(0.45), lineWidth: 1)
                )
                .shadow(color: accent.opacity(0.65), radius: 8, x: 0, y: 2)

            if combo >= 2 {
                Text("COMBO ×\(combo)")
                    .font(.system(size: 11.5, weight: .heavy, design: .rounded))
                    .foregroundStyle(Color(red: 0.14, green: 0.07, blue: 0.02))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(hotGold, in: Capsule())
                    .overlay(
                        Capsule()
                            .strokeBorder(Color.white.opacity(0.55), lineWidth: 1)
                    )
                    .shadow(color: hotGold.opacity(0.55), radius: 6, x: 0, y: 2)
            }
        }
        .padding(4)
        .fixedSize()
    }
}
