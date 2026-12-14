import AppKit
import CoreGraphics
import Foundation

func appleSquirclePath(in rect: CGRect) -> CGPath {
    let cx = rect.midX
    let cy = rect.midY
    let rx = rect.width * 0.5
    let ry = rect.height * 0.5
    let n: Double = 5.0
    let invN = 2.0 / n
    let steps = 256
    let path = CGMutablePath()
    for i in 0...steps {
        let theta = (Double(i) / Double(steps)) * 2.0 * Double.pi
        let ct = cos(theta)
        let st = sin(theta)
        let x = cx + rx * CGFloat(copysign(pow(abs(ct), invN), ct))
        let y = cy + ry * CGFloat(copysign(pow(abs(st), invN), st))
        if i == 0 {
            path.move(to: CGPoint(x: x, y: y))
        } else {
            path.addLine(to: CGPoint(x: x, y: y))
        }
    }
    path.closeSubpath()
    return path
}

func drawAppIcon(in ctx: CGContext, size: CGFloat) {
    let scale = size / 1024.0
    ctx.saveGState()
    ctx.scaleBy(x: scale, y: scale)
    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)
    ctx.interpolationQuality = .high

    let cs = CGColorSpaceCreateDeviceRGB()
    let bodyRect = CGRect(x: 100, y: 100, width: 824, height: 824)
    let squircle = appleSquirclePath(in: bodyRect)

    // Subtle ambient drop shadow
    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -18),
        blur: 36,
        color: CGColor(colorSpace: cs, components: [0.22, 0.04, 0.02, 0.34])!
    )
    ctx.addPath(squircle)
    ctx.setFillColor(CGColor(colorSpace: cs, components: [0.85, 0.22, 0.12, 1.0])!)
    ctx.fillPath()
    ctx.restoreGState()

    // Warm vermilion-to-amber background gradient clipped to squircle
    ctx.saveGState()
    ctx.addPath(squircle)
    ctx.clip()

    let bgColors = [
        CGColor(colorSpace: cs, components: [0.98, 0.44, 0.16, 1.0])!,
        CGColor(colorSpace: cs, components: [0.86, 0.16, 0.12, 1.0])!,
        CGColor(colorSpace: cs, components: [0.62, 0.08, 0.10, 1.0])!
    ] as CFArray
    if let bgGrad = CGGradient(colorsSpace: cs, colors: bgColors, locations: [0.0, 0.55, 1.0]) {
        ctx.drawLinearGradient(
            bgGrad,
            start: CGPoint(x: 512, y: 924),
            end: CGPoint(x: 512, y: 100),
            options: []
        )
    }

    // Top radial sheen
    let sheenColors = [
        CGColor(colorSpace: cs, components: [1.0, 0.88, 0.65, 0.28])!,
        CGColor(colorSpace: cs, components: [1.0, 0.88, 0.65, 0.0])!
    ] as CFArray
    if let sheenGrad = CGGradient(colorsSpace: cs, colors: sheenColors, locations: [0.0, 1.0]) {
        ctx.drawRadialGradient(
            sheenGrad,
            startCenter: CGPoint(x: 420, y: 820),
            startRadius: 20,
            endCenter: CGPoint(x: 420, y: 820),
            endRadius: 560,
            options: []
        )
    }

    // Crisp rim highlight
    ctx.addPath(squircle)
    ctx.setStrokeColor(CGColor(colorSpace: cs, components: [1.0, 0.92, 0.82, 0.30])!)
    ctx.setLineWidth(10)
    ctx.strokePath()
    ctx.restoreGState()

    // Central geometric lightning-whip glyph with soft glow shadow
    let bolt = CGMutablePath()
    bolt.move(to: CGPoint(x: 590, y: 760))
    bolt.addLine(to: CGPoint(x: 318, y: 500))
    bolt.addLine(to: CGPoint(x: 486, y: 500))
    bolt.addLine(to: CGPoint(x: 418, y: 248))
    bolt.addLine(to: CGPoint(x: 704, y: 526))
    bolt.addLine(to: CGPoint(x: 530, y: 526))
    bolt.closeSubpath()

    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -14),
        blur: 24,
        color: CGColor(colorSpace: cs, components: [0.25, 0.02, 0.02, 0.35])!
    )
    ctx.addPath(bolt)
    ctx.setFillColor(CGColor(colorSpace: cs, components: [1.0, 0.98, 0.95, 1.0])!)
    ctx.fillPath()
    ctx.restoreGState()

    ctx.restoreGState()
}

func renderPNG(size: Int, to url: URL) throws {
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: size,
        pixelsHigh: size,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else {
        throw NSError(domain: "generate_icon", code: 1)
    }

    NSGraphicsContext.saveGraphicsState()
    if let nsCtx = NSGraphicsContext(bitmapImageRep: rep) {
        NSGraphicsContext.current = nsCtx
        let cg = nsCtx.cgContext
        cg.clear(CGRect(x: 0, y: 0, width: size, height: size))
        drawAppIcon(in: cg, size: CGFloat(size))
    }
    NSGraphicsContext.restoreGraphicsState()

    guard let png = rep.representation(using: .png, properties: [:]) else {
        throw NSError(domain: "generate_icon", code: 2)
    }
    try png.write(to: url)
}

let args = CommandLine.arguments
guard args.count >= 2 else {
    fputs("Usage: generate_icon <output.iconset>\n", stderr)
    exit(1)
}

let iconsetURL = URL(fileURLWithPath: args[1], isDirectory: true)
try FileManager.default.createDirectory(at: iconsetURL, withIntermediateDirectories: true)

let specs: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024)
]

for (filename, px) in specs {
    try renderPNG(size: px, to: iconsetURL.appendingPathComponent(filename))
}
