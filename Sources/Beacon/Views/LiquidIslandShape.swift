import SwiftUI

enum DockEdge: String, CaseIterable, Codable, Sendable {
    case notch   // Fused directly into the physical MacBook Pro / Air hardware camera notch (flush at screen.frame.maxY)
    case top     // Docked beneath menu bar on non-notch displays (or off-center top edge)
    case bottom  // Docked flush to physical bottom bezel (screen.frame.minY)
    case floating
}

/// Custom animatable Apple Dynamic Island / Liquid Droplet shape.
///
/// - When `adhesion == 0` (floating): renders a smooth continuous liquid capsule / rounded rect inside the horizontal ear margin.
/// - When `adhesion -> 1` on `.top`: top edge meets the screen bezel flush with tangent-continuous concave liquid fillets ("ears") sweeping outward, while bottom corners stay lushly rounded.
/// - When `adhesion -> 1` on `.bottom`: exact vertical mirror — bottom edge adheres flush to the lower screen bezel with concave liquid fillets sweeping outward, while top corners stay lushly rounded.
struct LiquidIslandShape: InsettableShape {
    var dockEdge: DockEdge
    /// 0.0 = detached convex floating droplet, 1.0 = fully adhered flush to screen bezel with concave ears
    var adhesion: CGFloat
    /// Corner radius of the free (non-docked) corners
    var cornerRadius: CGFloat
    /// Horizontal flare radius of each concave liquid adhesion ear when `adhesion == 1`
    var earRadius: CGFloat = 15
    var insetAmount: CGFloat = 0

    var animatableData: AnimatablePair<CGFloat, AnimatablePair<CGFloat, CGFloat>> {
        get { AnimatablePair(adhesion, AnimatablePair(cornerRadius, earRadius)) }
        set {
            adhesion = newValue.first
            cornerRadius = newValue.second.first
            earRadius = newValue.second.second
        }
    }

    func inset(by amount: CGFloat) -> LiquidIslandShape {
        var copy = self
        copy.insetAmount += amount
        return copy
    }

    func path(in rawRect: CGRect) -> Path {
        let rect = rawRect.insetBy(dx: insetAmount, dy: insetAmount)
        let a = max(0, min(1, adhesion))
        let maxEar = min(earRadius, rect.width * 0.14, rect.height * 0.48)

        // Reserve horizontal ear space so the body stays rock-steady while liquid ears flare smoothly outward
        let bodyMinX = rect.minX + earRadius
        let bodyMaxX = rect.maxX - earRadius
        let bodyWidth = max(2, bodyMaxX - bodyMinX)
        let bodyHeight = max(2, rect.height)

        let freeR = max(2, min(cornerRadius - insetAmount, bodyWidth * 0.48, bodyHeight * 0.48))

        // Pure floating convex droplet
        if dockEdge == .floating || a <= 0.002 {
            let bodyRect = CGRect(x: bodyMinX, y: rect.minY, width: bodyWidth, height: bodyHeight)
            return Path(roundedRect: bodyRect, cornerRadius: freeR, style: .continuous)
        }

        let ear = maxEar * a
        // Docked corner radius melts smoothly from convex `freeR` -> 0 as adhesion builds,
        // while concave liquid ears flare smoothly from 0 -> `maxEar`.
        let dockedConvexR = freeR * max(0, 1.0 - a * 1.65)
        let fillet = max(0, (a - 0.18) / 0.82) * maxEar
        // Bezier handle tension (~0.5523 for circular-like smooth organic liquid curve)
        let k: CGFloat = 0.56

        var p = Path()

        if dockEdge == .top || dockEdge == .notch {
            let topY = rect.minY
            let botY = rect.maxY
            let bR = min(freeR, max(2, bodyHeight - fillet - 1))

            if fillet > 0.25 {
                // Top-left flared concave liquid ear meeting top screen edge flush
                p.move(to: CGPoint(x: bodyMinX - fillet, y: topY))
                p.addCurve(
                    to: CGPoint(x: bodyMinX, y: topY + fillet),
                    control1: CGPoint(x: bodyMinX - fillet * (1 - k), y: topY),
                    control2: CGPoint(x: bodyMinX, y: topY + fillet * (1 - k))
                )
            } else {
                p.move(to: CGPoint(x: bodyMinX + dockedConvexR, y: topY))
                p.addQuadCurve(
                    to: CGPoint(x: bodyMinX, y: topY + dockedConvexR),
                    control: CGPoint(x: bodyMinX, y: topY)
                )
            }

            // Left edge -> smooth bottom-left curve
            p.addLine(to: CGPoint(x: bodyMinX, y: botY - bR))
            p.addCurve(
                to: CGPoint(x: bodyMinX + bR, y: botY),
                control1: CGPoint(x: bodyMinX, y: botY - bR * (1 - k)),
                control2: CGPoint(x: bodyMinX + bR * (1 - k), y: botY)
            )

            // Bottom edge -> smooth bottom-right curve
            p.addLine(to: CGPoint(x: bodyMaxX - bR, y: botY))
            p.addCurve(
                to: CGPoint(x: bodyMaxX, y: botY - bR),
                control1: CGPoint(x: bodyMaxX - bR * (1 - k), y: botY),
                control2: CGPoint(x: bodyMaxX, y: botY - bR * (1 - k))
            )

            // Right edge -> top-right concave liquid ear
            if fillet > 0.25 {
                p.addLine(to: CGPoint(x: bodyMaxX, y: topY + fillet))
                p.addCurve(
                    to: CGPoint(x: bodyMaxX + fillet, y: topY),
                    control1: CGPoint(x: bodyMaxX, y: topY + fillet * (1 - k)),
                    control2: CGPoint(x: bodyMaxX + fillet * (1 - k), y: topY)
                )
            } else {
                p.addLine(to: CGPoint(x: bodyMaxX, y: topY + dockedConvexR))
                p.addQuadCurve(
                    to: CGPoint(x: bodyMaxX - dockedConvexR, y: topY),
                    control: CGPoint(x: bodyMaxX, y: topY)
                )
            }

            p.closeSubpath()
            _ = ear
            return p
        } else {
            // DOCKED TO BOTTOM: concave liquid ears fused to bottom bezel (`botY`), lush rounded top
            let topY = rect.minY
            let botY = rect.maxY
            let tR = min(freeR, max(2, bodyHeight - fillet - 1))

            if fillet > 0.25 {
                p.move(to: CGPoint(x: bodyMinX - fillet, y: botY))
                p.addCurve(
                    to: CGPoint(x: bodyMinX, y: botY - fillet),
                    control1: CGPoint(x: bodyMinX - fillet * (1 - k), y: botY),
                    control2: CGPoint(x: bodyMinX, y: botY - fillet * (1 - k))
                )
            } else {
                p.move(to: CGPoint(x: bodyMinX + dockedConvexR, y: botY))
                p.addQuadCurve(
                    to: CGPoint(x: bodyMinX, y: botY - dockedConvexR),
                    control: CGPoint(x: bodyMinX, y: botY)
                )
            }

            // Left edge -> smooth top-left curve
            p.addLine(to: CGPoint(x: bodyMinX, y: topY + tR))
            p.addCurve(
                to: CGPoint(x: bodyMinX + tR, y: topY),
                control1: CGPoint(x: bodyMinX, y: topY + tR * (1 - k)),
                control2: CGPoint(x: bodyMinX + tR * (1 - k), y: topY)
            )

            // Top edge -> smooth top-right curve
            p.addLine(to: CGPoint(x: bodyMaxX - tR, y: topY))
            p.addCurve(
                to: CGPoint(x: bodyMaxX, y: topY + tR),
                control1: CGPoint(x: bodyMaxX - tR * (1 - k), y: topY),
                control2: CGPoint(x: bodyMaxX, y: topY + tR * (1 - k))
            )

            // Right edge -> bottom-right concave liquid ear
            if fillet > 0.25 {
                p.addLine(to: CGPoint(x: bodyMaxX, y: botY - fillet))
                p.addCurve(
                    to: CGPoint(x: bodyMaxX + fillet, y: botY),
                    control1: CGPoint(x: bodyMaxX, y: botY - fillet * (1 - k)),
                    control2: CGPoint(x: bodyMaxX + fillet * (1 - k), y: botY)
                )
            } else {
                p.addLine(to: CGPoint(x: bodyMaxX, y: botY - dockedConvexR))
                p.addQuadCurve(
                    to: CGPoint(x: bodyMaxX - dockedConvexR, y: botY),
                    control: CGPoint(x: bodyMaxX, y: botY)
                )
            }

            p.closeSubpath()
            return p
        }
    }
}

/// Applies native macOS 26+ translucent Liquid Glass (`glassEffect`) to any Beacon shape
/// without stacking an opaque backing fill underneath, so live optical refraction and specular rims shine through.
struct LiquidDropletSurface<S: InsettableShape>: ViewModifier {
    let shape: S
    let tint: Color
    let interactive: Bool
    let isCompactGlass: Bool

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        if reduceTransparency {
            content
                .background(Color(red: 0.08, green: 0.085, blue: 0.10), in: shape)
                .clipShape(shape)
                .overlay(
                    shape
                        .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.6)
                        .allowsHitTesting(false)
                )
        } else if #available(macOS 26.0, *) {
            content
                .clipShape(shape)
                .glassEffect(
                    interactive ? .regular.tint(tint).interactive() : .regular.tint(tint),
                    in: shape
                )
        } else {
            content
                .background {
                    VisualEffectGlass(
                        material: isCompactGlass ? .popover : .hudWindow,
                        blendingMode: .behindWindow
                    )
                    .overlay(tint)
                    .clipShape(shape)
                }
                .clipShape(shape)
                .overlay(
                    shape
                        .strokeBorder(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(0.26),
                                    Color.white.opacity(0.08),
                                    Color.white.opacity(0.04)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 0.6
                        )
                        .allowsHitTesting(false)
                )
        }
    }
}

extension View {
    func liquidDropletSurface<S: InsettableShape>(
        shape: S,
        tint: Color,
        interactive: Bool = false,
        isCompactGlass: Bool = false
    ) -> some View {
        modifier(
            LiquidDropletSurface(
                shape: shape,
                tint: tint,
                interactive: interactive,
                isCompactGlass: isCompactGlass
            )
        )
    }
}
