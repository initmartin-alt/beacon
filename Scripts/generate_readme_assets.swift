import AppKit
import CoreGraphics

// Generates crisp Retina showcase visuals for Beacon v1.1.0's GitHub README:
// 1. hero.png   — Two-panel MacBook Pro Notch showcase:
//                 Left:  At Rest (main body tucked invisibly inside notch + floating translucent Liquid Glass LED pill)
//                 Right: Hover / Auto-Expand (frameless translucent Liquid Glass console with HDR emerald LEDs)
// 2. states.png — Optical micro-LED signal language strip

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

/// Hardware MacBook Pro camera notch path (flush along `rect.maxY`, crisp curved bottom corners).
func hardwareNotchPath(rect: CGRect, cornerRadius: CGFloat = 14) -> CGPath {
    let p = CGMutablePath()
    let k: CGFloat = 0.56
    let r = cornerRadius
    let ear: CGFloat = 10
    let minX = rect.minX
    let maxX = rect.maxX
    let minY = rect.minY
    let maxY = rect.maxY

    p.move(to: CGPoint(x: minX - ear, y: maxY))
    p.addCurve(
        to: CGPoint(x: minX, y: maxY - ear),
        control1: CGPoint(x: minX - ear * (1 - k), y: maxY),
        control2: CGPoint(x: minX, y: maxY - ear * (1 - k))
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
    p.addLine(to: CGPoint(x: maxX, y: maxY - ear))
    p.addCurve(
        to: CGPoint(x: maxX + ear, y: maxY),
        control1: CGPoint(x: maxX, y: maxY - ear * (1 - k)),
        control2: CGPoint(x: maxX + ear * (1 - k), y: maxY)
    )
    p.closeSubpath()
    return p
}

enum DemoLED {
    case hdrGreen, amber, coral, idle
}

func drawOpticalLED(ctx: CGContext, center: CGPoint, radius: CGFloat, kind: DemoLED) {
    ctx.saveGState()

    switch kind {
    case .hdrGreen:
        let halo = [
            rgba(0.10, 1.0, 0.42, 0.72),
            rgba(0.04, 0.96, 0.34, 0.28),
            rgba(0.02, 0.80, 0.28, 0.07),
            rgba(0.01, 0.50, 0.18, 0.0)
        ] as CFArray
        if let g = CGGradient(colorsSpace: cs, colors: halo, locations: [0.0, 0.34, 0.68, 1.0]) {
            ctx.drawRadialGradient(g, startCenter: center, startRadius: radius * 0.35, endCenter: center, endRadius: radius * 4.2, options: [])
        }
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
            rgba(1.0, 0.64, 0.14, 0.38),
            rgba(1.0, 0.58, 0.10, 0.11),
            rgba(1.0, 0.50, 0.05, 0.0)
        ] as CFArray
        if let g = CGGradient(colorsSpace: cs, colors: halo, locations: [0.0, 0.50, 1.0]) {
            ctx.drawRadialGradient(g, startCenter: center, startRadius: 0, endCenter: center, endRadius: radius * 2.9, options: [.drawsBeforeStartLocation])
        }
        let core = [
            rgba(1.0, 0.88, 0.54, 1.0),
            rgba(0.98, 0.64, 0.14, 1.0),
            rgba(0.84, 0.48, 0.08, 1.0)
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
            rgba(1.0, 0.36, 0.14, 0.48),
            rgba(1.0, 0.30, 0.10, 0.15),
            rgba(1.0, 0.25, 0.08, 0.0)
        ] as CFArray
        if let g = CGGradient(colorsSpace: cs, colors: halo, locations: [0.0, 0.50, 1.0]) {
            ctx.drawRadialGradient(g, startCenter: center, startRadius: 0, endCenter: center, endRadius: radius * 3.2, options: [.drawsBeforeStartLocation])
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
        ctx.setFillColor(rgba(0.18, 0.20, 0.24, 0.92))
        ctx.fillEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
        ctx.setStrokeColor(rgba(1, 1, 1, 0.14))
        ctx.setLineWidth(1.2)
        ctx.strokeEllipse(in: CGRect(x: center.x - radius + 0.6, y: center.y - radius + 0.6, width: radius * 2 - 1.2, height: radius * 2 - 1.2))
    }

    ctx.restoreGState()
}

/// Draws a realistic MacBook Pro top-half display vignette with rich studio wallpaper, subtle IDE window, menu bar & hardware notch.
func drawMacDisplayCard(ctx: CGContext, rect: CGRect, drawForeground: (CGContext, CGRect, CGRect) -> Void) {
    let screenPath = CGPath(roundedRect: rect, cornerWidth: 24, cornerHeight: 24, transform: nil)

    // Soft studio elevation shadow
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -18), blur: 48, color: rgba(0, 0, 0, 0.60))
    ctx.setFillColor(rgba(0.06, 0.065, 0.08, 1.0))
    ctx.addPath(screenPath)
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(screenPath)
    ctx.clip()

    // Refined deep alpine emerald-slate macOS wallpaper (shows off Liquid Glass refraction cleanly!)
    let wpGrad = CGGradient(
        colorsSpace: cs,
        colors: [
            rgba(0.055, 0.245, 0.195),
            rgba(0.032, 0.155, 0.135),
            rgba(0.038, 0.068, 0.085)
        ] as CFArray,
        locations: [0.0, 0.52, 1.0]
    )!
    ctx.drawLinearGradient(
        wpGrad,
        start: CGPoint(x: rect.minX + rect.width * 0.2, y: rect.maxY),
        end: CGPoint(x: rect.maxX - rect.width * 0.1, y: rect.minY),
        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
    )

    // Soft organic light ribbon in wallpaper behind the glass surface so Liquid Glass refraction reads clearly
    let lightBloom = CGGradient(
        colorsSpace: cs,
        colors: [rgba(0.22, 0.72, 0.54, 0.22), rgba(0.10, 0.44, 0.36, 0.0)] as CFArray,
        locations: [0.0, 1.0]
    )!
    ctx.drawRadialGradient(
        lightBloom,
        startCenter: CGPoint(x: rect.midX + 60, y: rect.maxY - 120),
        startRadius: 0,
        endCenter: CGPoint(x: rect.midX + 60, y: rect.maxY - 120),
        endRadius: 340,
        options: [.drawsBeforeStartLocation]
    )

    // Subtle precision coordinate grid lines (architectural engineering desktop feel)
    ctx.saveGState()
    ctx.setStrokeColor(rgba(0.60, 1.0, 0.85, 0.055))
    ctx.setLineWidth(1.0)
    for x in stride(from: rect.minX + 36, to: rect.maxX, by: 52) {
        ctx.move(to: CGPoint(x: x, y: rect.minY))
        ctx.addLine(to: CGPoint(x: x, y: rect.maxY - 46))
    }
    for y in stride(from: rect.minY + 36, to: rect.maxY - 46, by: 52) {
        ctx.move(to: CGPoint(x: rect.minX, y: y))
        ctx.addLine(to: CGPoint(x: rect.maxX, y: y))
    }
    ctx.strokePath()
    ctx.restoreGState()

    // Subtle lower-left light app window corner peeking in to show contrast over bright surfaces too
    let lightWin = CGRect(x: rect.minX + 34, y: rect.minY - 24, width: 320, height: 220)
    let lightWinPath = CGPath(roundedRect: lightWin, cornerWidth: 16, cornerHeight: 16, transform: nil)
    ctx.setFillColor(rgba(0.94, 0.95, 0.97, 0.90))
    ctx.addPath(lightWinPath)
    ctx.fillPath()
    for idx in 0..<3 {
        ctx.setFillColor(rgba(0.10, 0.12, 0.16, 0.16))
        ctx.fillEllipse(in: CGRect(x: lightWin.minX + 16 + CGFloat(idx) * 16, y: lightWin.maxY - 24, width: 9, height: 9))
    }
    for i in 0..<4 {
        let ly = lightWin.maxY - 58 - CGFloat(i) * 32
        let lw: CGFloat = [190, 240, 160, 210][i]
        ctx.setFillColor(rgba(0.10, 0.12, 0.16, i == 0 ? 0.14 : 0.06))
        ctx.addPath(CGPath(roundedRect: CGRect(x: lightWin.minX + 26, y: ly, width: lw, height: 8), cornerWidth: 4, cornerHeight: 4, transform: nil))
        ctx.fillPath()
    }

    // Subtle lower-right dark editor window
    let darkWin = CGRect(x: rect.maxX - 310, y: rect.minY - 28, width: 280, height: 210)
    let darkWinPath = CGPath(roundedRect: darkWin, cornerWidth: 16, cornerHeight: 16, transform: nil)
    ctx.setFillColor(rgba(0.08, 0.09, 0.11, 0.78))
    ctx.addPath(darkWinPath)
    ctx.fillPath()
    ctx.setStrokeColor(rgba(1, 1, 1, 0.07))
    ctx.setLineWidth(1)
    ctx.addPath(darkWinPath)
    ctx.strokePath()
    for i in 0..<4 {
        let ly = darkWin.maxY - 54 - CGFloat(i) * 30
        let lw: CGFloat = [150, 200, 130, 180][i]
        ctx.setFillColor(rgba(1, 1, 1, i == 0 ? 0.11 : 0.05))
        ctx.addPath(CGPath(roundedRect: CGRect(x: darkWin.minX + 24, y: ly, width: lw, height: 7), cornerWidth: 3.5, cornerHeight: 3.5, transform: nil))
        ctx.fillPath()
    }

    // Translucent macOS Menu Bar
    let menuBarH: CGFloat = 44
    let menuBarRect = CGRect(x: rect.minX, y: rect.maxY - menuBarH, width: rect.width, height: menuBarH)
    ctx.setFillColor(rgba(0.02, 0.08, 0.06, 0.28))
    ctx.fill(menuBarRect)

    // Left menu items (completely unobstructed!)
    drawText("   Beacon   File   Edit", at: CGPoint(x: rect.minX + 22, y: menuBarRect.minY + 12), font: .systemFont(ofSize: 13.5, weight: .medium), color: NSColor(white: 0.94, alpha: 0.88))

    // Right menu bar icons (completely clear of the notch!)
    drawOpticalLED(ctx: ctx, center: CGPoint(x: rect.maxX - 134, y: menuBarRect.midY), radius: 4.0, kind: .hdrGreen)
    drawText("100%   Mon 14:05", at: CGPoint(x: rect.maxX - 118, y: menuBarRect.minY + 13), font: .monospacedDigitSystemFont(ofSize: 12.5, weight: .medium), color: NSColor(white: 0.94, alpha: 0.86))

    // Physical MacBook Pro Hardware Camera Notch (pitch-black bezel cutout centered at top)
    let notchW: CGFloat = 224
    let notchH: CGFloat = 44
    let notchRect = CGRect(x: rect.midX - notchW * 0.5, y: rect.maxY - notchH, width: notchW, height: notchH)
    let notchPath = hardwareNotchPath(rect: notchRect, cornerRadius: 15)
    ctx.setFillColor(rgba(0.0, 0.0, 0.0, 1.0))
    ctx.addPath(notchPath)
    ctx.fillPath()

    // Subtle physical webcam lens glinting faintly inside the hardware notch
    ctx.setFillColor(rgba(0.07, 0.09, 0.13, 1.0))
    ctx.fillEllipse(in: CGRect(x: notchRect.midX - 5.5, y: notchRect.midY - 5.5, width: 11, height: 11))
    ctx.setFillColor(rgba(0.24, 0.34, 0.56, 0.45))
    ctx.fillEllipse(in: CGRect(x: notchRect.midX - 2.2, y: notchRect.midY - 1.5, width: 4.4, height: 4.4))

    drawForeground(ctx, rect, notchRect)

    ctx.restoreGState()

    // Crisp outer glass frame bezel
    ctx.addPath(screenPath)
    ctx.setStrokeColor(rgba(1, 1, 1, 0.15))
    ctx.setLineWidth(1.4)
    ctx.strokePath()
}

// MARK: - 1. Hero Showcase Banner (1600 x 880)

let heroData = makeBitmap(width: 1600, height: 880) { ctx, w, h in
    // Studio background (calm deep obsidian)
    let outerGrad = CGGradient(
        colorsSpace: cs,
        colors: [rgba(0.075, 0.085, 0.102), rgba(0.036, 0.040, 0.048)] as CFArray,
        locations: [0.0, 1.0]
    )!
    ctx.drawRadialGradient(
        outerGrad,
        startCenter: CGPoint(x: w * 0.50, y: h * 0.60),
        startRadius: 0,
        endCenter: CGPoint(x: w * 0.50, y: h * 0.50),
        endRadius: w * 0.70,
        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
    )

    let outerPad: CGFloat = 52
    let colGap: CGFloat = 32
    let cardW = (w - outerPad * 2 - colGap) * 0.5
    let cardH: CGFloat = 670
    let cardY: CGFloat = 136

    let leftCard = CGRect(x: outerPad, y: cardY, width: cardW, height: cardH)
    let rightCard = CGRect(x: outerPad + cardW + colGap, y: cardY, width: cardW, height: cardH)

    // =========================================================================
    // LEFT VIGNETTE: AT REST — HIDDEN IN NOTCH + FLOATING LIQUID GLASS LED PILL
    // =========================================================================
    drawMacDisplayCard(ctx: ctx, rect: leftCard) { ctx, screenRect, notchRect in
        // Dynamic-width translucent Liquid Glass LED pill suspended 9px beneath hardware notch (3 LEDs)
        let pillW: CGFloat = 104
        let pillH: CGFloat = 36
        let pillRect = CGRect(
            x: notchRect.midX - pillW * 0.5,
            y: notchRect.minY - 11 - pillH,
            width: pillW,
            height: pillH
        )
        let pillPath = CGPath(roundedRect: pillRect, cornerWidth: pillH * 0.5, cornerHeight: pillH * 0.5, transform: nil)

        // Soft levitation shadow
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -5), blur: 18, color: rgba(0, 0, 0, 0.34))
        ctx.setFillColor(rgba(0.04, 0.05, 0.07, 0.30))
        ctx.addPath(pillPath)
        ctx.fillPath()
        ctx.restoreGState()

        // Translucent frosted smoked Liquid Glass fill + inner top specular reflection
        ctx.saveGState()
        ctx.addPath(pillPath)
        ctx.clip()

        let pillGrad = CGGradient(
            colorsSpace: cs,
            colors: [
                rgba(0.28, 0.42, 0.38, 0.34),
                rgba(0.05, 0.08, 0.09, 0.44),
                rgba(0.14, 0.24, 0.22, 0.30)
            ] as CFArray,
            locations: [0.0, 0.55, 1.0]
        )!
        ctx.drawLinearGradient(
            pillGrad,
            start: CGPoint(x: pillRect.midX, y: pillRect.maxY),
            end: CGPoint(x: pillRect.midX, y: pillRect.minY),
            options: []
        )

        // 3 pure micro-LEDs (2 blazing HDR emerald green + 1 calm amber)
        drawOpticalLED(ctx: ctx, center: CGPoint(x: pillRect.midX - 27, y: pillRect.midY), radius: 5.8, kind: .hdrGreen)
        drawOpticalLED(ctx: ctx, center: CGPoint(x: pillRect.midX,      y: pillRect.midY), radius: 5.8, kind: .hdrGreen)
        drawOpticalLED(ctx: ctx, center: CGPoint(x: pillRect.midX + 27, y: pillRect.midY), radius: 5.4, kind: .amber)
        ctx.restoreGState()

        // Apple Liquid Glass refractive specular rim
        ctx.saveGState()
        ctx.addPath(pillPath)
        ctx.setStrokeColor(rgba(1, 1, 1, 0.34))
        ctx.setLineWidth(1.2)
        ctx.strokePath()
        ctx.restoreGState()

        // Crisp Keynote callout pointing to the dynamic-length pill
        let calloutY = pillRect.midY - 82
        ctx.saveGState()
        ctx.setStrokeColor(rgba(1, 1, 1, 0.24))
        ctx.setLineWidth(1.1)
        ctx.move(to: CGPoint(x: pillRect.midX, y: pillRect.minY - 8))
        ctx.addLine(to: CGPoint(x: pillRect.midX, y: calloutY + 34))
        ctx.strokePath()
        ctx.setFillColor(rgba(0.42, 1.0, 0.60, 0.90))
        ctx.fillEllipse(in: CGRect(x: pillRect.midX - 3, y: pillRect.minY - 11, width: 6, height: 6))
        ctx.restoreGState()

        drawText(
            "Dynamic-Length Liquid Glass Pill",
            at: CGPoint(x: screenRect.minX + 40, y: calloutY + 8),
            font: .systemFont(ofSize: 16, weight: .semibold),
            color: NSColor(white: 0.95, alpha: 0.95),
            alignment: .center,
            maxWidth: screenRect.width - 80
        )
        drawText(
            "Scales elastically with LED count · Main body hidden inside notch · Zero menu bar overlap",
            at: CGPoint(x: screenRect.minX + 40, y: calloutY - 15),
            font: .systemFont(ofSize: 12.5, weight: .regular),
            color: NSColor(white: 0.78, alpha: 0.80),
            alignment: .center,
            maxWidth: screenRect.width - 80
        )

        // Show miniature scaling progression (1 LED -> 2 LEDs -> 4 LEDs) below for clarity
        let demoCounts = [1, 2, 4]
        let demoY = calloutY - 96
        let totalRowW: CGFloat = 46 + 70 + 118 + 36
        var curX = screenRect.midX - totalRowW * 0.5
        for count in demoCounts {
            let w: CGFloat = CGFloat(count) * 24 + 22
            let h: CGFloat = 30
            let r = CGRect(x: curX, y: demoY, width: w, height: h)
            let p = CGPath(roundedRect: r, cornerWidth: h * 0.5, cornerHeight: h * 0.5, transform: nil)
            ctx.saveGState()
            ctx.setFillColor(rgba(0.05, 0.09, 0.10, 0.42))
            ctx.addPath(p)
            ctx.fillPath()
            ctx.addPath(p)
            ctx.clip()
            for idx in 0..<count {
                let lx = r.minX + 23 + CGFloat(idx) * 24
                drawOpticalLED(ctx: ctx, center: CGPoint(x: lx, y: r.midY), radius: 4.8, kind: idx == 0 ? .hdrGreen : .amber)
            }
            ctx.restoreGState()
            ctx.setStrokeColor(rgba(1, 1, 1, 0.26))
            ctx.setLineWidth(1.0)
            ctx.addPath(p)
            ctx.strokePath()
            curX += w + 18
        }
    }

    // =========================================================================
    // RIGHT VIGNETTE: HOVER / AUTO-EXPAND — FRAMELESS LIQUID GLASS CONSOLE
    // =========================================================================
    drawMacDisplayCard(ctx: ctx, rect: rightCard) { ctx, _, notchRect in
        let cardW: CGFloat = 460
        let cardH: CGFloat = 290
        let consoleRect = CGRect(
            x: notchRect.midX - cardW * 0.5,
            y: notchRect.minY - 11 - cardH,
            width: cardW,
            height: cardH
        )
        let consolePath = CGPath(roundedRect: consoleRect, cornerWidth: 28, cornerHeight: 28, transform: nil)

        // Elevated floating glass shadow
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 36, color: rgba(0, 0, 0, 0.44))
        ctx.setFillColor(rgba(0.035, 0.042, 0.055, 0.56))
        ctx.addPath(consolePath)
        ctx.fillPath()
        ctx.restoreGState()

        // Translucent dark smoked Liquid Glass body (no nested dark-green row boxes!)
        ctx.saveGState()
        ctx.addPath(consolePath)
        ctx.clip()

        let glassGrad = CGGradient(
            colorsSpace: cs,
            colors: [
                rgba(0.085, 0.145, 0.130, 0.62),
                rgba(0.038, 0.048, 0.062, 0.72),
                rgba(0.045, 0.065, 0.075, 0.68)
            ] as CFArray,
            locations: [0.0, 0.52, 1.0]
        )!
        ctx.drawLinearGradient(
            glassGrad,
            start: CGPoint(x: consoleRect.midX, y: consoleRect.maxY),
            end: CGPoint(x: consoleRect.midX, y: consoleRect.minY),
            options: []
        )

        // Clean single-line Apple-native header (52px tall)
        let hdrY = consoleRect.maxY - 35
        drawText("Beacon", at: CGPoint(x: consoleRect.minX + 22, y: hdrY), font: .systemFont(ofSize: 16.5, weight: .semibold), color: NSColor(white: 0.94, alpha: 0.92))

        // Restrained dot counters
        ctx.setFillColor(rgba(0.28, 0.92, 0.48, 1.0))
        ctx.fillEllipse(in: CGRect(x: consoleRect.minX + 96, y: hdrY + 7, width: 7, height: 7))
        drawText("2 done", at: CGPoint(x: consoleRect.minX + 109, y: hdrY + 1), font: .monospacedDigitSystemFont(ofSize: 14.5, weight: .medium), color: NSColor(white: 0.84, alpha: 0.82))

        ctx.setFillColor(rgba(0.95, 0.68, 0.24, 1.0))
        ctx.fillEllipse(in: CGRect(x: consoleRect.minX + 174, y: hdrY + 7, width: 7, height: 7))
        drawText("1 running", at: CGPoint(x: consoleRect.minX + 187, y: hdrY + 1), font: .monospacedDigitSystemFont(ofSize: 14.5, weight: .regular), color: NSColor(white: 0.72, alpha: 0.62))

        // Subtle monochrome frameless right icons
        drawText("⌃", at: CGPoint(x: consoleRect.maxX - 66, y: hdrY - 1), font: .systemFont(ofSize: 16, weight: .medium), color: NSColor(white: 0.82, alpha: 0.50))
        drawText("≡", at: CGPoint(x: consoleRect.maxX - 36, y: hdrY), font: .systemFont(ofSize: 16, weight: .medium), color: NSColor(white: 0.82, alpha: 0.50))

        // Hairline header separator
        ctx.setFillColor(rgba(1, 1, 1, 0.08))
        ctx.fill(CGRect(x: consoleRect.minX + 20, y: consoleRect.maxY - 54, width: consoleRect.width - 40, height: 1))

        // 3 frameless, spacious rows (zero card-in-card slop!)
        let rows: [(DemoLED, String, String, String, Bool)] = [
            (.hdrGreen, "Refactor Metal EDR green LED shader", "Codex  ·  beacon", "now", true),
            (.hdrGreen, "Implement notch-tucked Liquid Glass pill", "Antigravity  ·  beacon", "1m", true),
            (.amber,    "Verify SQLite WAL read-only lock safety", "Codex  ·  core-monitor", "4m", false)
        ]

        for (idx, row) in rows.enumerated() {
            let rowTop = consoleRect.maxY - 62 - CGFloat(idx) * 74
            let rowMidY = rowTop - 36

            drawOpticalLED(ctx: ctx, center: CGPoint(x: consoleRect.minX + 38, y: rowMidY), radius: 6.2, kind: row.0)

            drawText(
                row.1,
                at: CGPoint(x: consoleRect.minX + 68, y: rowMidY + 3),
                font: .systemFont(ofSize: 17, weight: row.4 ? .medium : .regular),
                color: row.4 ? NSColor(white: 0.96, alpha: 0.96) : NSColor(white: 0.84, alpha: 0.78),
                maxWidth: 326
            )
            drawText(
                row.2,
                at: CGPoint(x: consoleRect.minX + 68, y: rowMidY - 20),
                font: .systemFont(ofSize: 14, weight: .regular),
                color: NSColor(white: 0.76, alpha: 0.52)
            )
            drawText(
                row.3,
                at: CGPoint(x: consoleRect.maxX - 68, y: rowMidY - 8),
                font: .monospacedDigitSystemFont(ofSize: 14, weight: .regular),
                color: row.4 ? NSColor(white: 0.80, alpha: 0.56) : NSColor(white: 0.72, alpha: 0.38),
                alignment: .right,
                maxWidth: 46
            )

            if idx < rows.count - 1 {
                ctx.setFillColor(rgba(1, 1, 1, 0.07))
                ctx.fill(CGRect(x: consoleRect.minX + 68, y: rowTop - 74, width: consoleRect.width - 88, height: 1))
            }
        }
        ctx.restoreGState()

        // Crisp translucent Liquid Glass outer specular rim
        ctx.saveGState()
        ctx.addPath(consolePath)
        ctx.setStrokeColor(rgba(1, 1, 1, 0.24))
        ctx.setLineWidth(1.25)
        ctx.strokePath()
        ctx.restoreGState()
    }

    // Clean Keynote captions beneath both display vignettes
    drawText(
        "AT REST · COLLAPSED",
        at: CGPoint(x: leftCard.minX, y: 84),
        font: .systemFont(ofSize: 12, weight: .semibold),
        color: NSColor(calibratedRed: 0.42, green: 0.94, blue: 0.58, alpha: 0.90),
        tracking: 1.6,
        alignment: .center,
        maxWidth: leftCard.width
    )
    drawText(
        "Tucked invisibly inside the notch · Translucent LED pill floats below",
        at: CGPoint(x: leftCard.minX, y: 54),
        font: .systemFont(ofSize: 15, weight: .medium),
        color: NSColor(white: 0.84, alpha: 0.90),
        alignment: .center,
        maxWidth: leftCard.width
    )

    drawText(
        "HOVER-TO-PEEK · AUTO-EXPAND",
        at: CGPoint(x: rightCard.minX, y: 84),
        font: .systemFont(ofSize: 12, weight: .semibold),
        color: NSColor(calibratedRed: 0.42, green: 0.94, blue: 0.58, alpha: 0.90),
        tracking: 1.6,
        alignment: .center,
        maxWidth: rightCard.width
    )
    drawText(
        "Morphs smoothly into a frameless Liquid Glass console · HDR green focal point",
        at: CGPoint(x: rightCard.minX, y: 54),
        font: .systemFont(ofSize: 15, weight: .medium),
        color: NSColor(white: 0.84, alpha: 0.90),
        alignment: .center,
        maxWidth: rightCard.width
    )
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
        (.hdrGreen, "READY · HDR GREEN", "Finished & unread (blue dot)", "rgba16Float EDR up to 8.0× · 0 FPS", rgba(0.08, 0.24, 0.14, 0.26)),
        (.amber,    "RUNNING · AMBER",   "Actively generating or running tools", "Calm 18 FPS coalesced sine breath", rgba(0.24, 0.16, 0.06, 0.20)),
        (.coral,    "WAITING · CORAL",   "Paused for approval or user input", "Rhythmic attention pulse", rgba(0.26, 0.12, 0.08, 0.20)),
        (.idle,     "STANDBY · HIDDEN",  "All sessions read & auto-cleared", "Tucked inside notch · 0px clutter", rgba(0.14, 0.16, 0.20, 0.24))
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
            color: idx == 0 ? NSColor(calibratedRed: 0.42, green: 0.96, blue: 0.58, alpha: 1) : NSColor(white: 0.90, alpha: 1),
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
