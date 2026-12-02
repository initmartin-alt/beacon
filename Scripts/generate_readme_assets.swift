import AppKit
import CoreGraphics

// Generates crisp, pixel-accurate Retina showcase assets for Beacon's GitHub README
// matching Beacon's real LiquidIslandShape geometry, typography, and HDR green LED optics.

let args = CommandLine.arguments
guard args.count >= 2 else {
    fputs("Usage: generate_readme_assets.swift <output_dir>\n", stderr)
    exit(1)
}

let outDir = args[1]
try? FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)

let cs = CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()

func rgba(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1.0) -> CGColor {
    CGColor(colorSpace: cs, components: [r, g, b, a])!
}

func makeBitmap(width: Int, height: Int, draw: (CGContext, CGFloat, CGFloat) -> Void) -> Data? {
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: width,
        pixelsHigh: height,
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

    ctx.setShouldAntialias(true)
    ctx.setAllowsAntialiasing(true)
    ctx.interpolationQuality = .high

    draw(ctx, CGFloat(width), CGFloat(height))

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

/// Draws text in standard AppKit bottom-left coordinate space (`flipped: false`).
func drawText(
    _ text: String,
    at point: CGPoint,
    font: NSFont,
    color: NSColor,
    tracking: CGFloat = 0,
    alignment: NSTextAlignment = .left,
    maxWidth: CGFloat? = nil
) {
    let para = NSMutableParagraphStyle()
    para.alignment = alignment
    para.lineBreakMode = .byTruncatingTail
    let attrs: [NSAttributedString.Key: Any] = [
        .font: font,
        .foregroundColor: color,
        .kern: tracking,
        .paragraphStyle: para
    ]
    let str = NSAttributedString(string: text, attributes: attrs)
    if let maxWidth {
        let size = str.size()
        let rect = NSRect(x: point.x, y: point.y, width: maxWidth, height: ceil(size.height) + 2)
        str.draw(in: rect)
    } else {
        str.draw(at: point)
    }
}

/// Exact LiquidIslandShape CGPath in bottom-left AppKit coordinates:
/// - `dockTop == true`: flush along `rect.maxY` with concave liquid ears flaring outward left & right, rounded bottom.
/// - `dockTop == false`: flush along `rect.minY` with concave liquid ears flaring outward left & right, rounded top.
func liquidIslandPath(bodyRect: CGRect, dockTop: Bool, cornerRadius: CGFloat, earRadius: CGFloat) -> CGPath {
    let p = CGMutablePath()
    let k: CGFloat = 0.56
    let minX = bodyRect.minX
    let maxX = bodyRect.maxX
    let minY = bodyRect.minY
    let maxY = bodyRect.maxY
    let f = earRadius
    let r = min(cornerRadius, bodyRect.width * 0.45, bodyRect.height - f - 2)

    if dockTop {
        // Flush top edge = maxY; rounded bottom = minY
        p.move(to: CGPoint(x: minX - f, y: maxY))
        p.addCurve(
            to: CGPoint(x: minX, y: maxY - f),
            control1: CGPoint(x: minX - f * (1 - k), y: maxY),
            control2: CGPoint(x: minX, y: maxY - f * (1 - k))
        )
        p.addLine(to: CGPoint(x: minX, y: minY + r))
        p.addCurve(
            to: CGPoint(x: minX + r, y: minY),
            control1: CGPoint(x: minX, y: minY + r * (1 - k)),
            control2: CGPoint(x: minX + r * (1 - k), y: minY)
        )
        p.addLine(to: CGPoint(x: maxX - r, y: minY))
        p.addCurve(
            to: CGPoint(x: maxX, y: minY + r),
            control1: CGPoint(x: maxX - r * (1 - k), y: minY),
            control2: CGPoint(x: maxX, y: minY + r * (1 - k))
        )
        p.addLine(to: CGPoint(x: maxX, y: maxY - f))
        p.addCurve(
            to: CGPoint(x: maxX + f, y: maxY),
            control1: CGPoint(x: maxX, y: maxY - f * (1 - k)),
            control2: CGPoint(x: maxX + f * (1 - k), y: maxY)
        )
        p.closeSubpath()
    } else {
        // Flush bottom edge = minY; rounded top = maxY
        p.move(to: CGPoint(x: minX - f, y: minY))
        p.addCurve(
            to: CGPoint(x: minX, y: minY + f),
            control1: CGPoint(x: minX - f * (1 - k), y: minY),
            control2: CGPoint(x: minX, y: minY + f * (1 - k))
        )
        p.addLine(to: CGPoint(x: minX, y: maxY - r))
        p.addCurve(
            to: CGPoint(x: minX + r, y: maxY),
            control1: CGPoint(x: minX, y: maxY - r * (1 - k)),
            control2: CGPoint(x: minX + r * (1 - k), y: maxY)
        )
        p.addLine(to: CGPoint(x: maxX - r, y: maxY))
        p.addCurve(
            to: CGPoint(x: maxX, y: maxY - r),
            control1: CGPoint(x: maxX - r * (1 - k), y: maxY),
            control2: CGPoint(x: maxX, y: maxY - r * (1 - k))
        )
        p.addLine(to: CGPoint(x: maxX, y: minY + f))
        p.addCurve(
            to: CGPoint(x: maxX + f, y: minY),
            control1: CGPoint(x: maxX, y: minY + f * (1 - k)),
            control2: CGPoint(x: maxX + f * (1 - k), y: minY)
        )
        p.closeSubpath()
    }
    return p
}

enum DemoLED {
    case hdrGreen, amber, coral, idle
}

func drawOpticalLED(ctx: CGContext, center: CGPoint, radius: CGFloat, kind: DemoLED) {
    ctx.saveGState()

    switch kind {
    case .hdrGreen:
        // Wide luminous emerald HDR bloom
        let halo = [
            rgba(0.10, 1.0, 0.42, 0.72),
            rgba(0.04, 0.96, 0.34, 0.30),
            rgba(0.02, 0.80, 0.28, 0.08),
            rgba(0.01, 0.50, 0.18, 0.0)
        ] as CFArray
        if let g = CGGradient(colorsSpace: cs, colors: halo, locations: [0.0, 0.34, 0.68, 1.0]) {
            ctx.drawRadialGradient(g, startCenter: center, startRadius: radius * 0.4, endCenter: center, endRadius: radius * 4.4, options: [])
        }
        // Incandescent emerald-mint core
        let core = [
            rgba(0.88, 1.0, 0.92, 1.0),
            rgba(0.24, 1.0, 0.52, 1.0),
            rgba(0.04, 0.92, 0.32, 1.0)
        ] as CFArray
        ctx.addEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
        ctx.clip()
        if let g = CGGradient(colorsSpace: cs, colors: core, locations: [0.0, 0.52, 1.0]) {
            ctx.drawRadialGradient(
                g,
                startCenter: CGPoint(x: center.x - radius * 0.18, y: center.y + radius * 0.18),
                startRadius: 0,
                endCenter: center,
                endRadius: radius * 1.08,
                options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
            )
        }

    case .amber:
        let halo = [
            rgba(1.0, 0.64, 0.12, 0.40),
            rgba(1.0, 0.58, 0.08, 0.12),
            rgba(1.0, 0.50, 0.05, 0.0)
        ] as CFArray
        if let g = CGGradient(colorsSpace: cs, colors: halo, locations: [0.0, 0.50, 1.0]) {
            ctx.drawRadialGradient(g, startCenter: center, startRadius: 0, endCenter: center, endRadius: radius * 3.0, options: [.drawsBeforeStartLocation])
        }
        let core = [
            rgba(1.0, 0.88, 0.54, 1.0),
            rgba(0.98, 0.64, 0.14, 1.0),
            rgba(0.82, 0.46, 0.06, 1.0)
        ] as CFArray
        ctx.addEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
        ctx.clip()
        if let g = CGGradient(colorsSpace: cs, colors: core, locations: [0.0, 0.55, 1.0]) {
            ctx.drawRadialGradient(
                g,
                startCenter: CGPoint(x: center.x - radius * 0.18, y: center.y + radius * 0.18),
                startRadius: 0,
                endCenter: center,
                endRadius: radius * 1.05,
                options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
            )
        }

    case .coral:
        let halo = [
            rgba(1.0, 0.36, 0.14, 0.52),
            rgba(1.0, 0.30, 0.10, 0.16),
            rgba(1.0, 0.25, 0.08, 0.0)
        ] as CFArray
        if let g = CGGradient(colorsSpace: cs, colors: halo, locations: [0.0, 0.50, 1.0]) {
            ctx.drawRadialGradient(g, startCenter: center, startRadius: 0, endCenter: center, endRadius: radius * 3.4, options: [.drawsBeforeStartLocation])
        }
        let core = [
            rgba(1.0, 0.78, 0.58, 1.0),
            rgba(1.0, 0.38, 0.14, 1.0),
            rgba(0.84, 0.22, 0.06, 1.0)
        ] as CFArray
        ctx.addEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
        ctx.clip()
        if let g = CGGradient(colorsSpace: cs, colors: core, locations: [0.0, 0.52, 1.0]) {
            ctx.drawRadialGradient(
                g,
                startCenter: CGPoint(x: center.x - radius * 0.18, y: center.y + radius * 0.18),
                startRadius: 0,
                endCenter: center,
                endRadius: radius * 1.05,
                options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
            )
        }

    case .idle:
        ctx.setFillColor(rgba(0.18, 0.20, 0.24, 0.95))
        ctx.fillEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
        ctx.setStrokeColor(rgba(1, 1, 1, 0.14))
        ctx.setLineWidth(1.2)
        ctx.strokeEllipse(in: CGRect(x: center.x - radius + 0.6, y: center.y - radius + 0.6, width: radius * 2 - 1.2, height: radius * 2 - 1.2))
    }

    ctx.restoreGState()
}

// MARK: - 1. Hero Showcase Banner (1600 x 920)

let heroData = makeBitmap(width: 1600, height: 920) { ctx, w, h in
    // Outer studio background (rich deep obsidian charcoal with subtle radial ambient light)
    let outerGrad = CGGradient(
        colorsSpace: cs,
        colors: [rgba(0.085, 0.095, 0.118), rgba(0.042, 0.046, 0.056)] as CFArray,
        locations: [0.0, 1.0]
    )!
    ctx.drawRadialGradient(
        outerGrad,
        startCenter: CGPoint(x: w * 0.50, y: h * 0.62),
        startRadius: 40,
        endCenter: CGPoint(x: w * 0.50, y: h * 0.50),
        endRadius: w * 0.68,
        options: [.drawsAfterEndLocation]
    )

    // Subtle emerald studio floor glow echoing the HDR LED
    let emeraldWash = CGGradient(
        colorsSpace: cs,
        colors: [rgba(0.04, 0.55, 0.25, 0.12), rgba(0.02, 0.30, 0.14, 0.0)] as CFArray,
        locations: [0.0, 1.0]
    )!
    ctx.drawRadialGradient(
        emeraldWash,
        startCenter: CGPoint(x: w * 0.44, y: h * 0.60),
        startRadius: 20,
        endCenter: CGPoint(x: w * 0.44, y: h * 0.60),
        endRadius: 480,
        options: []
    )

    // Mockup Mac display viewport inside the studio canvas
    let screenRect = CGRect(x: 96, y: 84, width: w - 192, height: h - 168)
    let screenPath = CGPath(roundedRect: screenRect, cornerWidth: 26, cornerHeight: 26, transform: nil)

    // Soft studio drop shadow behind Mac screen frame
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -20), blur: 55, color: rgba(0, 0, 0, 0.65))
    ctx.setFillColor(rgba(0.07, 0.075, 0.09, 1.0))
    ctx.addPath(screenPath)
    ctx.fillPath()
    ctx.restoreGState()

    // Clip inside Mac screen viewport
    ctx.saveGState()
    ctx.addPath(screenPath)
    ctx.clip()

    // Refined abstract macOS dark desktop wallpaper (smooth obsidian-indigo-slate contour)
    let wpGrad = CGGradient(
        colorsSpace: cs,
        colors: [rgba(0.11, 0.13, 0.17), rgba(0.075, 0.082, 0.102), rgba(0.055, 0.060, 0.074)] as CFArray,
        locations: [0.0, 0.52, 1.0]
    )!
    ctx.drawLinearGradient(
        wpGrad,
        start: CGPoint(x: screenRect.minX, y: screenRect.maxY),
        end: CGPoint(x: screenRect.maxX, y: screenRect.minY),
        options: []
    )

    // Subtle geometric architectural diagonal grid accents in wallpaper
    ctx.saveGState()
    ctx.setStrokeColor(rgba(1, 1, 1, 0.028))
    ctx.setLineWidth(1.0)
    for x in stride(from: screenRect.minX - 400, to: screenRect.maxX + 400, by: 64) {
        ctx.move(to: CGPoint(x: x, y: screenRect.minY))
        ctx.addLine(to: CGPoint(x: x + 360, y: screenRect.maxY))
    }
    ctx.strokePath()
    ctx.restoreGState()

    // Subtle blurred IDE / Codex / Antigravity background window silhouettes for realistic depth
    let leftWin = CGRect(x: screenRect.minX + 44, y: screenRect.minY + 116, width: 640, height: 500)
    let leftWinPath = CGPath(roundedRect: leftWin, cornerWidth: 16, cornerHeight: 16, transform: nil)
    ctx.setFillColor(rgba(0.11, 0.12, 0.145, 0.72))
    ctx.addPath(leftWinPath)
    ctx.fillPath()
    ctx.setStrokeColor(rgba(1, 1, 1, 0.06))
    ctx.setLineWidth(1)
    ctx.addPath(leftWinPath)
    ctx.strokePath()

    // Minimalist code lines inside left background window
    for i in 0..<11 {
        let ly = leftWin.maxY - 64 - CGFloat(i) * 34
        let lw: CGFloat = [220, 340, 280, 190, 390, 260, 310, 170, 350, 240, 290][i]
        let lx = leftWin.minX + (i % 3 == 0 ? 32 : 56)
        let r = CGRect(x: lx, y: ly, width: lw, height: 8)
        ctx.setFillColor(rgba(1, 1, 1, i == 0 ? 0.11 : 0.048))
        ctx.addPath(CGPath(roundedRect: r, cornerWidth: 4, cornerHeight: 4, transform: nil))
        ctx.fillPath()
    }
    // macOS traffic lights (dimmed inactive)
    for (idx, cx) in [0, 1, 2].enumerated() {
        ctx.setFillColor(rgba(1, 1, 1, 0.12))
        ctx.fillEllipse(in: CGRect(x: leftWin.minX + 18 + CGFloat(idx) * 18, y: leftWin.maxY - 26, width: 10, height: 10))
        _ = cx
    }

    // Subtle right background window (light-toned Codex canvas showing contrast!)
    let rightWin = CGRect(x: screenRect.maxX - 580, y: screenRect.minY + 132, width: 536, height: 470)
    let rightWinPath = CGPath(roundedRect: rightWin, cornerWidth: 16, cornerHeight: 16, transform: nil)
    ctx.setFillColor(rgba(0.92, 0.93, 0.95, 0.86))
    ctx.addPath(rightWinPath)
    ctx.fillPath()
    for idx in 0..<3 {
        ctx.setFillColor(rgba(0.10, 0.12, 0.16, 0.14))
        ctx.fillEllipse(in: CGRect(x: rightWin.minX + 18 + CGFloat(idx) * 18, y: rightWin.maxY - 26, width: 10, height: 10))
    }
    for i in 0..<9 {
        let ly = rightWin.maxY - 64 - CGFloat(i) * 38
        let lw: CGFloat = [260, 380, 320, 210, 360, 290, 240, 340, 180][i]
        let r = CGRect(x: rightWin.minX + 36, y: ly, width: lw, height: 9)
        ctx.setFillColor(rgba(0.10, 0.12, 0.16, i == 0 ? 0.14 : 0.065))
        ctx.addPath(CGPath(roundedRect: r, cornerWidth: 4.5, cornerHeight: 4.5, transform: nil))
        ctx.fillPath()
    }

    // macOS Top Menu Bar
    let menuBarH: CGFloat = 34
    let menuBarRect = CGRect(x: screenRect.minX, y: screenRect.maxY - menuBarH, width: screenRect.width, height: menuBarH)
    ctx.setFillColor(rgba(0.06, 0.065, 0.078, 0.88))
    ctx.fill(menuBarRect)
    ctx.setFillColor(rgba(1, 1, 1, 0.07))
    ctx.fill(CGRect(x: screenRect.minX, y: menuBarRect.minY, width: screenRect.width, height: 1))

    drawText("   Beacon   File   Edit   View", at: CGPoint(x: screenRect.minX + 22, y: menuBarRect.minY + 8), font: .systemFont(ofSize: 13.5, weight: .medium), color: NSColor(white: 0.86, alpha: 0.9))
    drawText("Tue 16:20", at: CGPoint(x: screenRect.maxX - 96, y: menuBarRect.minY + 8), font: .monospacedDigitSystemFont(ofSize: 13, weight: .medium), color: NSColor(white: 0.84, alpha: 0.9))
    // Tiny green Beacon status dot in menu bar
    drawOpticalLED(ctx: ctx, center: CGPoint(x: screenRect.maxX - 118, y: menuBarRect.midY), radius: 4.2, kind: .hdrGreen)

    // macOS Bottom Dock Pill (centered-left, leaving open space on the right wing!)
    let dockRect = CGRect(x: screenRect.minX + 210, y: screenRect.minY + 12, width: 470, height: 56)
    let dockPath = CGPath(roundedRect: dockRect, cornerWidth: 18, cornerHeight: 18, transform: nil)
    ctx.setFillColor(rgba(0.14, 0.15, 0.18, 0.72))
    ctx.addPath(dockPath)
    ctx.fillPath()
    ctx.setStrokeColor(rgba(1, 1, 1, 0.14))
    ctx.setLineWidth(1)
    ctx.addPath(dockPath)
    ctx.strokePath()

    // Abstract Dock app squircles
    let dockPalette: [CGColor] = [
        rgba(0.24, 0.56, 0.96), rgba(0.18, 0.20, 0.24), rgba(0.95, 0.44, 0.30),
        rgba(0.16, 0.17, 0.20), rgba(0.14, 0.78, 0.46), rgba(0.32, 0.35, 0.42),
        rgba(0.55, 0.42, 0.92), rgba(0.22, 0.24, 0.28), rgba(0.34, 0.36, 0.40)
    ]
    for (idx, col) in dockPalette.enumerated() {
        let ix = dockRect.minX + 16 + CGFloat(idx) * 49
        let ir = CGRect(x: ix, y: dockRect.minY + 9, width: 38, height: 38)
        ctx.setFillColor(col)
        ctx.addPath(CGPath(roundedRect: ir, cornerWidth: 10, cornerHeight: 10, transform: nil))
        ctx.fillPath()
    }

    // =========================================================================
    // HERO ELEMENT A: TOP DYNAMIC ISLAND (Expanded Downward from Menu Bar!)
    // =========================================================================
    let topIslandW: CGFloat = 468
    let topIslandH: CGFloat = 258
    let topBodyRect = CGRect(
        x: screenRect.midX - topIslandW * 0.5,
        y: menuBarRect.minY - topIslandH,
        width: topIslandW,
        height: topIslandH
    )
    let topPath = liquidIslandPath(bodyRect: topBodyRect, dockTop: true, cornerRadius: 32, earRadius: 22)

    // Soft natural shadow (zero clipping!)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 32, color: rgba(0, 0, 0, 0.46))
    ctx.setFillColor(rgba(0.032, 0.068, 0.048, 0.92))
    ctx.addPath(topPath)
    ctx.fillPath()
    ctx.restoreGState()

    // Liquid Glass obsidian emerald gradient fill inside shape
    ctx.saveGState()
    ctx.addPath(topPath)
    ctx.clip()

    let glassFill = CGGradient(
        colorsSpace: cs,
        colors: [rgba(0.045, 0.088, 0.062, 0.94), rgba(0.030, 0.046, 0.042, 0.96)] as CFArray,
        locations: [0.0, 1.0]
    )!
    ctx.drawLinearGradient(
        glassFill,
        start: CGPoint(x: topBodyRect.midX, y: topBodyRect.maxY),
        end: CGPoint(x: topBodyRect.midX, y: topBodyRect.minY),
        options: []
    )

    // Subtle emerald ambient light wash behind row 1
    let row1Rect = CGRect(x: topBodyRect.minX + 10, y: topBodyRect.maxY - 54 - 64, width: topBodyRect.width - 20, height: 60)
    ctx.setFillColor(rgba(0.06, 0.36, 0.16, 0.24))
    ctx.addPath(CGPath(roundedRect: row1Rect, cornerWidth: 15, cornerHeight: 15, transform: nil))
    ctx.fillPath()

    // Header bar at top of expanded island
    let hdrY = topBodyRect.maxY - 34
    ctx.setFillColor(rgba(0.32, 0.98, 0.52, 0.85))
    ctx.addPath(CGPath(roundedRect: CGRect(x: topBodyRect.minX + 20, y: hdrY + 5, width: 18, height: 4), cornerWidth: 2, cornerHeight: 2, transform: nil))
    ctx.fillPath()
    drawText("BEACON", at: CGPoint(x: topBodyRect.minX + 46, y: hdrY - 1), font: .monospacedSystemFont(ofSize: 13, weight: .semibold), color: NSColor(white: 0.64, alpha: 1), tracking: 1.5)
    drawText("1 DONE", at: CGPoint(x: topBodyRect.minX + 124, y: hdrY - 1), font: .monospacedSystemFont(ofSize: 12.5, weight: .bold), color: NSColor(calibratedRed: 0.36, green: 0.98, blue: 0.54, alpha: 1))
    drawText("2 RUN", at: CGPoint(x: topBodyRect.minX + 188, y: hdrY - 1), font: .monospacedSystemFont(ofSize: 12.5, weight: .medium), color: NSColor(calibratedRed: 0.94, green: 0.68, blue: 0.28, alpha: 1))

    // Collapse & Settings pill circles
    for cx in [topBodyRect.maxX - 66, topBodyRect.maxX - 32] {
        ctx.setFillColor(rgba(1, 1, 1, 0.08))
        ctx.fillEllipse(in: CGRect(x: cx - 13, y: hdrY - 6, width: 26, height: 26))
    }
    drawText("⌃", at: CGPoint(x: topBodyRect.maxX - 71, y: hdrY - 4), font: .systemFont(ofSize: 14, weight: .semibold), color: NSColor(white: 0.72, alpha: 1))
    drawText("≡", at: CGPoint(x: topBodyRect.maxX - 37, y: hdrY - 3), font: .systemFont(ofSize: 14, weight: .medium), color: NSColor(white: 0.72, alpha: 1))

    // Header divider
    ctx.setFillColor(rgba(1, 1, 1, 0.08))
    ctx.fill(CGRect(x: topBodyRect.minX + 18, y: topBodyRect.maxY - 50, width: topBodyRect.width - 36, height: 1))

    // 3 realistic open-source sample session rows
    let rows: [(DemoLED, String, String, String, Bool)] = [
        (.hdrGreen, "Refactor Metal EDR green LED shader", "Codex  ·  beacon", "now", true),
        (.amber, "Magnetic bezel adhesion physics", "Antigravity  ·  beacon", "2m", false),
        (.amber, "Verify SQLite WAL read-only lock safety", "Codex  ·  core-monitor", "6m", false)
    ]

    for (idx, row) in rows.enumerated() {
        let rowTop = topBodyRect.maxY - 56 - CGFloat(idx) * 64
        let rowMidY = rowTop - 31
        drawOpticalLED(ctx: ctx, center: CGPoint(x: topBodyRect.minX + 36, y: rowMidY), radius: 6.2, kind: row.0)

        drawText(
            row.1,
            at: CGPoint(x: topBodyRect.minX + 64, y: rowMidY + 2),
            font: .systemFont(ofSize: 16.5, weight: row.4 ? .semibold : .medium),
            color: row.4 ? NSColor(white: 0.98, alpha: 1) : NSColor(white: 0.86, alpha: 1),
            maxWidth: 326
        )
        drawText(
            row.2,
            at: CGPoint(x: topBodyRect.minX + 64, y: rowMidY - 19),
            font: .systemFont(ofSize: 13.5, weight: .regular),
            color: NSColor(white: 0.56, alpha: 1)
        )
        drawText(
            row.3,
            at: CGPoint(x: topBodyRect.maxX - 66, y: rowMidY - 8),
            font: .monospacedSystemFont(ofSize: 13.5, weight: .medium),
            color: row.4 ? NSColor(calibratedRed: 0.42, green: 0.96, blue: 0.56, alpha: 1) : NSColor(white: 0.50, alpha: 1),
            alignment: .right,
            maxWidth: 46
        )

        if idx < rows.count - 1 {
            ctx.setFillColor(rgba(1, 1, 1, 0.06))
            ctx.fill(CGRect(x: topBodyRect.minX + 64, y: rowTop - 64, width: topBodyRect.width - 84, height: 1))
        }
    }
    ctx.restoreGState()

    // Specular Fresnel emerald-white rim around top island
    ctx.saveGState()
    ctx.addPath(topPath)
    ctx.setStrokeColor(rgba(0.42, 1.0, 0.60, 0.34))
    ctx.setLineWidth(1.3)
    ctx.strokePath()
    ctx.restoreGState()

    // =========================================================================
    // HERO ELEMENT B: BOTTOM-DOCKED COMPACT PILL (Flush to Physical Pixel 0!)
    // =========================================================================
    let pillW: CGFloat = 310
    let pillH: CGFloat = 52
    let pillRect = CGRect(
        x: screenRect.maxX - pillW - 110,
        y: screenRect.minY,
        width: pillW,
        height: pillH
    )
    let pillPath = liquidIslandPath(bodyRect: pillRect, dockTop: false, cornerRadius: 24, earRadius: 19)

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: 6), blur: 22, color: rgba(0, 0, 0, 0.36))
    ctx.setFillColor(rgba(0.032, 0.068, 0.048, 0.94))
    ctx.addPath(pillPath)
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(pillPath)
    ctx.clip()
    drawOpticalLED(ctx: ctx, center: CGPoint(x: pillRect.minX + 28, y: pillRect.midY), radius: 5.5, kind: .hdrGreen)
    drawOpticalLED(ctx: ctx, center: CGPoint(x: pillRect.minX + 52, y: pillRect.midY), radius: 5.0, kind: .amber)
    drawOpticalLED(ctx: ctx, center: CGPoint(x: pillRect.minX + 74, y: pillRect.midY), radius: 5.0, kind: .amber)
    drawText("1 DONE", at: CGPoint(x: pillRect.minX + 98, y: pillRect.midY - 8), font: .monospacedSystemFont(ofSize: 13, weight: .bold), color: NSColor(calibratedRed: 0.38, green: 0.98, blue: 0.56, alpha: 1))
    drawText("2 RUN", at: CGPoint(x: pillRect.minX + 162, y: pillRect.midY - 8), font: .monospacedSystemFont(ofSize: 13, weight: .medium), color: NSColor(calibratedRed: 0.94, green: 0.68, blue: 0.28, alpha: 1))
    drawText("⌃", at: CGPoint(x: pillRect.maxX - 30, y: pillRect.midY - 10), font: .systemFont(ofSize: 15, weight: .semibold), color: NSColor(white: 0.66, alpha: 1))
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(pillPath)
    ctx.setStrokeColor(rgba(0.42, 1.0, 0.60, 0.34))
    ctx.setLineWidth(1.3)
    ctx.strokePath()
    ctx.restoreGState()

    // =========================================================================
    // SUBTLE KEYNOTE CALLOUT ANNOTATIONS
    // =========================================================================
    func drawCallout(from dot: CGPoint, to labelPt: CGPoint, title: String, subtitle: String, alignRight: Bool) {
        ctx.saveGState()
        ctx.setStrokeColor(rgba(1, 1, 1, 0.28))
        ctx.setLineWidth(1.2)
        ctx.move(to: dot)
        ctx.addLine(to: CGPoint(x: labelPt.x, y: dot.y))
        ctx.strokePath()

        ctx.setFillColor(rgba(0.42, 1.0, 0.60, 0.92))
        ctx.fillEllipse(in: CGRect(x: dot.x - 3.5, y: dot.y - 3.5, width: 7, height: 7))

        let tx = alignRight ? (labelPt.x - 260) : (labelPt.x + 12)
        let align: NSTextAlignment = alignRight ? .right : .left
        drawText(title, at: CGPoint(x: tx, y: dot.y + 4), font: .systemFont(ofSize: 15, weight: .semibold), color: NSColor(white: 0.94, alpha: 1), alignment: align, maxWidth: 250)
        drawText(subtitle, at: CGPoint(x: tx, y: dot.y - 16), font: .systemFont(ofSize: 12.5, weight: .regular), color: NSColor(white: 0.62, alpha: 1), alignment: align, maxWidth: 250)
        ctx.restoreGState()
    }

    drawCallout(
        from: CGPoint(x: topBodyRect.minX - 6, y: topBodyRect.maxY - 87),
        to: CGPoint(x: topBodyRect.minX - 88, y: topBodyRect.maxY - 87),
        title: "True Metal EDR / HDR LED",
        subtitle: "Emits >1.0× green on XDR · 0 FPS idle",
        alignRight: true
    )

    drawCallout(
        from: CGPoint(x: topBodyRect.maxX + 20, y: topBodyRect.maxY - 12),
        to: CGPoint(x: topBodyRect.maxX + 96, y: topBodyRect.maxY - 12),
        title: "Liquid Glass Adhesion",
        subtitle: "Concave ears fuse flush to screen bezel",
        alignRight: false
    )

    // Bottom pill clean caption right above it
    drawText(
        "Docked to physical bottom bezel (y = 0) · Expands upward on completion",
        at: CGPoint(x: pillRect.minX - 90, y: pillRect.maxY + 14),
        font: .systemFont(ofSize: 13, weight: .medium),
        color: NSColor(white: 0.72, alpha: 0.92),
        alignment: .center,
        maxWidth: pillRect.width + 180
    )

    ctx.restoreGState()

    // Crisp outer glass bezel rim around Mac display mockup
    ctx.addPath(screenPath)
    ctx.setStrokeColor(rgba(1, 1, 1, 0.16))
    ctx.setLineWidth(1.5)
    ctx.strokePath()
}

if let heroData {
    try? heroData.write(to: URL(fileURLWithPath: "\(outDir)/hero.png"))
}

// MARK: - 2. LED States Strip (1600 x 260)

let statesData = makeBitmap(width: 1600, height: 260) { ctx, w, h in
    ctx.setFillColor(rgba(0.052, 0.056, 0.068, 1.0))
    ctx.addPath(CGPath(roundedRect: CGRect(x: 0, y: 0, width: w, height: h), cornerWidth: 24, cornerHeight: 24, transform: nil))
    ctx.fillPath()

    let cards: [(DemoLED, String, String, String, CGColor)] = [
        (.hdrGreen, "READY · HDR GREEN", "Finished & unread (blue dot)", "rgba16Float EDR up to 8.0× · 0 FPS", rgba(0.06, 0.32, 0.14, 0.28)),
        (.amber, "RUNNING · AMBER", "Actively generating or running tools", "Calm 18 FPS coalesced sine breath", rgba(0.32, 0.20, 0.04, 0.18)),
        (.coral, "WAITING · CORAL", "Paused for approval or user input", "Rhythmic attention pulse", rgba(0.34, 0.12, 0.06, 0.20)),
        (.idle, "STANDBY · MATTE", "All sessions read & auto-cleared", "Unlit diode · ~0.1% CPU", rgba(0.14, 0.16, 0.20, 0.24))
    ]

    let pad: CGFloat = 24
    let gap: CGFloat = 18
    let cardW = (w - pad * 2 - gap * 3) / 4.0
    let cardH = h - pad * 2

    for (idx, c) in cards.enumerated() {
        let cx = pad + CGFloat(idx) * (cardW + gap)
        let r = CGRect(x: cx, y: pad, width: cardW, height: cardH)
        let path = CGPath(roundedRect: r, cornerWidth: 18, cornerHeight: 18, transform: nil)

        ctx.saveGState()
        ctx.setFillColor(c.4)
        ctx.addPath(path)
        ctx.fillPath()
        ctx.setStrokeColor(rgba(1, 1, 1, idx == 0 ? 0.16 : 0.08))
        ctx.setLineWidth(1.2)
        ctx.addPath(path)
        ctx.strokePath()
        ctx.restoreGState()

        drawOpticalLED(ctx: ctx, center: CGPoint(x: r.minX + 46, y: r.maxY - 56), radius: 10.5, kind: c.0)

        drawText(
            c.1,
            at: CGPoint(x: r.minX + 24, y: r.minY + 76),
            font: .monospacedSystemFont(ofSize: 13.5, weight: .bold),
            color: idx == 0 ? NSColor(calibratedRed: 0.42, green: 0.98, blue: 0.56, alpha: 1) : NSColor(white: 0.90, alpha: 1),
            tracking: 0.8
        )
        drawText(
            c.2,
            at: CGPoint(x: r.minX + 24, y: r.minY + 48),
            font: .systemFont(ofSize: 14, weight: .medium),
            color: NSColor(white: 0.78, alpha: 1),
            maxWidth: cardW - 44
        )
        drawText(
            c.3,
            at: CGPoint(x: r.minX + 24, y: r.minY + 24),
            font: .monospacedSystemFont(ofSize: 11.5, weight: .regular),
            color: NSColor(white: 0.50, alpha: 1),
            maxWidth: cardW - 44
        )
    }
}

if let statesData {
    try? statesData.write(to: URL(fileURLWithPath: "\(outDir)/states.png"))
}
