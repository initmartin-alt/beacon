import AppKit
import CoreGraphics

// Generates a crisp precision dark-anodized hardware bezel + luminous emerald LED macOS app iconset.
let args = CommandLine.arguments
guard args.count >= 2 else {
    fputs("Usage: generate_icon.swift <output_iconset_dir>\n", stderr)
    exit(1)
}

let iconsetDir = args[1]
let fm = FileManager.default
try? fm.createDirectory(atPath: iconsetDir, withIntermediateDirectories: true)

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

func renderIcon(size: Int) -> Data? {
    let s = CGFloat(size)
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: size,
        pixelsHigh: size,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .calibratedRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else { return nil }

    NSGraphicsContext.saveGraphicsState()
    guard let ctx = NSGraphicsContext(bitmapImageRep: rep)?.cgContext else { return nil }
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)

    let cs = CGColorSpaceCreateDeviceRGB()

    // Squircle-like macOS rounded container inset nicely
    let inset = s * 0.095
    let cardRect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let corner = cardRect.width * 0.225
    let cardPath = CGPath(roundedRect: cardRect, cornerWidth: corner, cornerHeight: corner, transform: nil)

    // Subtle drop shadow + dark anodized metallic gradient
    ctx.saveGState()
    ctx.addPath(cardPath)
    ctx.clip()

    let bgColors = [
        CGColor(colorSpace: cs, components: [0.13, 0.145, 0.17, 1.0])!,
        CGColor(colorSpace: cs, components: [0.055, 0.062, 0.075, 1.0])!
    ] as CFArray
    if let bgGrad = CGGradient(colorsSpace: cs, colors: bgColors, locations: [0.0, 1.0]) {
        ctx.drawLinearGradient(
            bgGrad,
            start: CGPoint(x: s * 0.5, y: cardRect.maxY),
            end: CGPoint(x: s * 0.5, y: cardRect.minY),
            options: []
        )
    }

    let center = CGPoint(x: s * 0.5, y: s * 0.5)

    // Wide emerald atmospheric spill inside dark faceplate
    let haloColors = [
        CGColor(colorSpace: cs, components: [0.08, 1.0, 0.36, 0.58])!,
        CGColor(colorSpace: cs, components: [0.04, 0.90, 0.30, 0.22])!,
        CGColor(colorSpace: cs, components: [0.02, 0.65, 0.22, 0.0])!
    ] as CFArray
    if let haloGrad = CGGradient(colorsSpace: cs, colors: haloColors, locations: [0.0, 0.42, 1.0]) {
        ctx.drawRadialGradient(
            haloGrad,
            startCenter: center,
            startRadius: s * 0.04,
            endCenter: center,
            endRadius: s * 0.38,
            options: []
        )
    }

    // Recessed brushed metal bezel ring around LED lens
    let bezelR = s * 0.22
    let bezelRect = CGRect(x: center.x - bezelR, y: center.y - bezelR, width: bezelR * 2, height: bezelR * 2)
    ctx.setFillColor(CGColor(colorSpace: cs, components: [0.03, 0.035, 0.045, 0.92])!)
    ctx.fillEllipse(in: bezelRect)

    ctx.setStrokeColor(CGColor(colorSpace: cs, components: [1.0, 1.0, 1.0, 0.14])!)
    ctx.setLineWidth(max(1.0, s * 0.012))
    ctx.strokeEllipse(in: bezelRect)

    // Luminous emerald LED lens dome
    let ledR = s * 0.165
    let ledRect = CGRect(x: center.x - ledR, y: center.y - ledR, width: ledR * 2, height: ledR * 2)
    ctx.saveGState()
    ctx.addEllipse(in: ledRect)
    ctx.clip()

    let ledColors = [
        CGColor(colorSpace: cs, components: [0.76, 1.0, 0.84, 1.0])!,
        CGColor(colorSpace: cs, components: [0.16, 1.0, 0.42, 1.0])!,
        CGColor(colorSpace: cs, components: [0.03, 0.72, 0.24, 1.0])!
    ] as CFArray
    if let ledGrad = CGGradient(colorsSpace: cs, colors: ledColors, locations: [0.0, 0.48, 1.0]) {
        ctx.drawRadialGradient(
            ledGrad,
            startCenter: CGPoint(x: center.x - ledR * 0.18, y: center.y + ledR * 0.22),
            startRadius: 0,
            endCenter: center,
            endRadius: ledR * 1.05,
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
        )
    }
    ctx.restoreGState()

    // Outer specular rim on card edge
    ctx.restoreGState()
    ctx.addPath(cardPath)
    ctx.setStrokeColor(CGColor(colorSpace: cs, components: [1.0, 1.0, 1.0, 0.16])!)
    ctx.setLineWidth(max(1.0, s * 0.01))
    ctx.strokePath()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

for (filename, px) in specs {
    if let data = renderIcon(size: px) {
        let outURL = URL(fileURLWithPath: iconsetDir).appendingPathComponent(filename)
        try? data.write(to: outURL)
    }
}
