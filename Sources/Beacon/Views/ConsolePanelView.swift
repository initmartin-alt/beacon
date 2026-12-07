import SwiftUI
import AppKit

/// Native macOS dark frosted-glass backing fallback for macOS 14–15 (macOS 26+ uses native Liquid Glass `.glassEffect`).
final class DraggableVisualEffectView: NSVisualEffectView {
    override var mouseDownCanMoveWindow: Bool { false }
}

struct VisualEffectGlass: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .hudWindow
    var blendingMode: NSVisualEffectView.BlendingMode = .behindWindow

    func makeNSView(context: Context) -> DraggableVisualEffectView {
        let view = DraggableVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
        view.appearance = NSAppearance(named: .darkAqua)
        return view
    }

    func updateNSView(_ nsView: DraggableVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
        nsView.state = .active
    }
}

// MARK: - Stage Interactive Geometry (Reported to AppKit Hit-Testing & Hover Engine)

struct StageInteractiveGeometry: Equatable {
    /// Visible glass surface bounds in SwiftUI top-down stage coordinates (origin = top-left of 520×520 stage).
    let visibleRect: CGRect
    /// All click- and hover-active rects in SwiftUI top-down stage coordinates (everything outside clicks straight through).
    let interactiveRects: [CGRect]
    /// Vertical distance from stage top edge to the visible surface top edge (non-zero when suspended beneath hardware notch).
    let topInset: CGFloat
}

// MARK: - Direct-Manipulation Physics Drag & Click Surface

struct DragInteractionCallbacks {
    let onDragBegan: @MainActor (CGPoint) -> Void
    let onDragChanged: @MainActor (CGPoint) -> Void
    let onDragEnded: @MainActor (CGPoint, CGPoint) -> Void
}

final class MagneticDragNSView: NSView {
    var callbacks: DragInteractionCallbacks?
    var onPressChanged: ((Bool) -> Void)?
    var onClick: (() -> Void)?
    var onDoubleClick: (() -> Void)?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        guard let window else { return }

        if event.clickCount == 2, let onDoubleClick {
            onDoubleClick()
            return
        }

        let startScreenPt = NSEvent.mouseLocation
        var didDrag = false

        // Keep short ring buffer of recent global pointer samples to compute release velocity
        var samples: [(pt: CGPoint, t: CFTimeInterval)] = [(startScreenPt, CACurrentMediaTime())]

        onPressChanged?(true)

        window.trackEvents(
            matching: [.leftMouseDragged, .leftMouseUp],
            timeout: 60.0,
            mode: .eventTracking
        ) { [weak self] nextEvent, stop in
            guard let self, let nextEvent else {
                stop.pointee = true
                return
            }

            let curPt = NSEvent.mouseLocation
            let nowT = CACurrentMediaTime()

            switch nextEvent.type {
            case .leftMouseDragged:
                if !didDrag {
                    let dist = hypot(curPt.x - startScreenPt.x, curPt.y - startScreenPt.y)
                    if dist >= 3.5 {
                        didDrag = true
                        self.onPressChanged?(false)
                        // Execute synchronously on MainActor inside `.eventTracking` so drag tracks 1:1 with zero latency!
                        MainActor.assumeIsolated {
                            self.callbacks?.onDragBegan(startScreenPt)
                        }
                    }
                }

                if didDrag {
                    samples.append((curPt, nowT))
                    if samples.count > 6 {
                        samples.removeFirst(samples.count - 6)
                    }
                    MainActor.assumeIsolated {
                        self.callbacks?.onDragChanged(curPt)
                    }
                }

            case .leftMouseUp:
                stop.pointee = true

            default:
                break
            }
        }

        onPressChanged?(false)

        if didDrag {
            let endPt = NSEvent.mouseLocation
            let endT = CACurrentMediaTime()
            let velocity = Self.computeVelocity(samples: samples, endPt: endPt, endT: endT)
            MainActor.assumeIsolated {
                self.callbacks?.onDragEnded(endPt, velocity)
            }
        } else if event.clickCount == 1 {
            onClick?()
        }
    }

    private static func computeVelocity(samples: [(pt: CGPoint, t: CFTimeInterval)], endPt: CGPoint, endT: CFTimeInterval) -> CGPoint {
        // Use a sample ~30–80ms ago for smooth, jitter-free flick velocity
        guard let ref = samples.first(where: { endT - $0.t <= 0.085 }) ?? samples.first else {
            return .zero
        }
        let dt = max(0.016, endT - ref.t)
        let vx = (endPt.x - ref.pt.x) / CGFloat(dt)
        let vy = (endPt.y - ref.pt.y) / CGFloat(dt)
        let maxV: CGFloat = 2400
        return CGPoint(
            x: max(-maxV, min(maxV, vx)),
            y: max(-maxV, min(maxV, vy))
        )
    }
}

struct MagneticDragSurface: NSViewRepresentable {
    let callbacks: DragInteractionCallbacks
    var onPressChanged: ((Bool) -> Void)? = nil
    var onClick: (() -> Void)? = nil
    var onDoubleClick: (() -> Void)? = nil

    func makeNSView(context: Context) -> MagneticDragNSView {
        let view = MagneticDragNSView()
        view.callbacks = callbacks
        view.onPressChanged = onPressChanged
        view.onClick = onClick
        view.onDoubleClick = onDoubleClick
        return view
    }

    func updateNSView(_ nsView: MagneticDragNSView, context: Context) {
        nsView.callbacks = callbacks
        nsView.onPressChanged = onPressChanged
        nsView.onClick = onClick
        nsView.onDoubleClick = onDoubleClick
    }
}

// MARK: - Subtle Monochrome Header Icon Button (Hover-Activated)

private struct HeaderIconButton: View {
    let systemName: String
    let isActive: Bool
    let helpText: String
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(
                    (isHovered || isActive)
                        ? Color.white.opacity(0.92)
                        : Color.white.opacity(0.46)
                )
                .frame(width: 24, height: 24)
                .background(
                    Color.white.opacity(isActive ? 0.14 : (isHovered ? 0.10 : 0.0)),
                    in: Circle()
                )
        }
        .buttonStyle(.plain)
        .help(helpText)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) {
                isHovered = hovering
            }
        }
    }
}

// MARK: - Liquid Glass Dynamic Island & Floating Notch Pill Console

struct ConsolePanelView: View {
    @ObservedObject var coordinator: SessionCoordinator
    @ObservedObject var settings: AppSettings
    let dragCallbacks: DragInteractionCallbacks
    let onInteractiveGeometryChange: (StageInteractiveGeometry) -> Void
    let onManualCollapse: () -> Void
    let onDockToTopCenter: () -> Void
    let onDockToBottom: () -> Void
    let onQuit: () -> Void

    @State private var showSettings = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    // Fixed transparent stage dimensions — the NSWindow NEVER resizes on expand/collapse,
    // making upward/downward drift physically impossible.
    static let stageWidth: CGFloat = 520
    static let stageHeight: CGFloat = 520
    static let earMargin: CGFloat = 15

    // Notch-tucked floating Liquid Glass LED pill dimensions
    static let notchDropGap: CGFloat = 6
    static let notchPillHeight: CGFloat = 24
    static let maxDirectPillLEDs: Int = 8

    // Expanded console & non-notch compact pill dimensions (8pt-aligned system)
    static let expandedBodyWidth: CGFloat = 336
    static let compactIdleBodyWidth: CGFloat = 152
    static let compactHeight: CGFloat = 34

    private static let headerHeight: CGFloat = 38
    private static let rowHeight: CGFloat = 50
    private static let emptyRowHeight: CGFloat = 52
    private static let maxVisibleRows: Int = 7

    private var isVisuallyCompact: Bool {
        settings.isVisuallyCompact
    }

    private var isNotchFused: Bool {
        settings.dockEdge == .notch && settings.adhesion > 0.35
    }

    private var notchWidth: CGFloat {
        max(160, settings.currentScreenNotchWidth)
    }

    private var notchHeight: CGFloat {
        max(30, settings.currentScreenNotchHeight)
    }

    /// True when docked into the hardware notch, collapsed, and zero active/unread sessions exist:
    /// the entire app tucks invisibly inside the physical camera notch so zero pixels clutter the desktop.
    private var isNotchHiddenStandby: Bool {
        isNotchFused && isVisuallyCompact && coordinator.sessions.isEmpty
    }

    /// Dynamic width of the translucent Liquid Glass LED pill suspended beneath the hardware notch.
    /// Scales organically with the exact number of live LEDs (1 LED -> 30pt ... 8 LEDs -> 156pt).
    private var notchPillWidth: CGFloat {
        let count = coordinator.sessions.count
        guard count > 0 else {
            return min(136, notchWidth - 28)
        }
        if count <= Self.maxDirectPillLEDs {
            // Each 20pt LED canvas overlaps by 2pt (18pt pitch) + 12pt total horizontal glass padding
            return CGFloat(count) * 18 + 12
        } else {
            // 7 LEDs + subtle tabular overflow count (+N), still strictly narrower than the 185pt hardware notch
            return CGFloat(Self.maxDirectPillLEDs - 1) * 18 + 36
        }
    }

    private var expandedPanelHeight: CGFloat {
        let count = coordinator.sessions.count
        if count == 0 {
            return Self.headerHeight + 1 + Self.emptyRowHeight + 8
        }
        let visibleCount = min(count, Self.maxVisibleRows)
        return Self.headerHeight + 1 + CGFloat(visibleCount) * Self.rowHeight + 12
    }

    /// Width of the non-notch compact pill (`.top` / `.bottom` / `.floating`) — also scales cleanly with LED count.
    private var nonNotchCompactBodyWidth: CGFloat {
        let count = coordinator.sessions.count
        guard count > 0 else { return Self.compactIdleBodyWidth }
        let ledCount = min(count, 5)
        let ledsW = CGFloat(ledCount) * 18 + 2
        let summaryW: CGFloat = (coordinator.readyCount > 0 && coordinator.runningCount > 0) ? 74 : 46
        return max(144, ledsW + summaryW + 46)
    }

    private var nonNotchBodyWidth: CGFloat {
        isVisuallyCompact ? nonNotchCompactBodyWidth : Self.expandedBodyWidth
    }

    private var nonNotchShapeWidth: CGFloat {
        nonNotchBodyWidth + Self.earMargin * 2
    }

    private var nonNotchHeight: CGFloat {
        isVisuallyCompact ? Self.compactHeight : expandedPanelHeight
    }

    // Active surface dimensions for the notch-suspended floating Liquid Glass view
    private var notchSurfaceWidth: CGFloat {
        if isNotchHiddenStandby {
            return min(136, notchWidth - 28)
        }
        return isVisuallyCompact ? notchPillWidth : Self.expandedBodyWidth
    }

    private var notchSurfaceHeight: CGFloat {
        if isNotchHiddenStandby {
            return max(18, notchHeight - 10)
        }
        return isVisuallyCompact ? Self.notchPillHeight : expandedPanelHeight
    }

    private var notchSurfaceTopOffset: CGFloat {
        isNotchHiddenStandby ? 4 : (notchHeight + Self.notchDropGap)
    }

    private var notchCornerRadius: CGFloat {
        isVisuallyCompact ? (Self.notchPillHeight * 0.5) : 22
    }

    private var nonNotchCornerRadius: CGFloat {
        isVisuallyCompact ? (Self.compactHeight * 0.5) : 22
    }

    private var nonNotchIslandShape: LiquidIslandShape {
        LiquidIslandShape(
            dockEdge: settings.dockEdge,
            adhesion: settings.adhesion,
            cornerRadius: nonNotchCornerRadius,
            earRadius: Self.earMargin
        )
    }

    /// Pure translucent smoked Liquid Glass tint (NO muddy green wash — lets the Metal HDR green LED remain the sole focal point).
    private var pillGlassTint: Color {
        Color(red: 0.04, green: 0.05, blue: 0.07).opacity(0.28)
    }

    private var expandedGlassTint: Color {
        Color(red: 0.035, green: 0.04, blue: 0.055).opacity(0.56)
    }

    private var activeNotchGlassTint: Color {
        isVisuallyCompact ? pillGlassTint : expandedGlassTint
    }

    private var activeNonNotchGlassTint: Color {
        isVisuallyCompact ? Color(red: 0.04, green: 0.05, blue: 0.07).opacity(0.38) : expandedGlassTint
    }

    /// Apple Dynamic Island elastic spring (or crisp fade when Reduce Motion is enabled).
    private var morphAnimation: Animation {
        reduceMotion
            ? .easeOut(duration: 0.16)
            : .spring(response: 0.38, dampingFraction: 0.80)
    }

    private var verticalAlignment: Alignment {
        settings.expandsUpward ? .bottom : .top
    }

    private var currentInteractiveGeometry: StageInteractiveGeometry {
        let stageW = Self.stageWidth
        let stageH = Self.stageHeight

        if isNotchFused {
            let notchRect = CGRect(
                x: (stageW - notchWidth) * 0.5,
                y: 0,
                width: notchWidth,
                height: notchHeight
            )

            if isNotchHiddenStandby {
                return StageInteractiveGeometry(
                    visibleRect: notchRect,
                    interactiveRects: [notchRect],
                    topInset: 0
                )
            }

            let surfaceW = notchSurfaceWidth
            let surfaceH = notchSurfaceHeight
            let topY = notchHeight + Self.notchDropGap
            let surfaceX = (stageW - surfaceW) * 0.5
            let visibleRect = CGRect(x: surfaceX, y: topY, width: surfaceW, height: surfaceH)

            if isVisuallyCompact {
                // Include the narrow 6pt vertical bridge directly above the LED pill so gliding down from the notch never drops hover,
                // while leaving everything to the left & right of the pill 100% click-through!
                let pillWithBridge = CGRect(
                    x: surfaceX,
                    y: notchHeight,
                    width: surfaceW,
                    height: Self.notchDropGap + surfaceH
                )
                return StageInteractiveGeometry(
                    visibleRect: visibleRect,
                    interactiveRects: [notchRect, pillWithBridge],
                    topInset: topY
                )
            } else {
                let notchBridge = CGRect(
                    x: (stageW - notchWidth) * 0.5,
                    y: 0,
                    width: notchWidth,
                    height: topY
                )
                return StageInteractiveGeometry(
                    visibleRect: visibleRect,
                    interactiveRects: [notchBridge, visibleRect],
                    topInset: topY
                )
            }
        }

        // Non-notch modes (`.top`, `.bottom`, `.floating`)
        let w = nonNotchShapeWidth
        let h = nonNotchHeight
        let x = (stageW - w) * 0.5
        let y = settings.expandsUpward ? (stageH - h) : 0
        let rect = CGRect(x: x, y: y, width: w, height: h)
        return StageInteractiveGeometry(
            visibleRect: rect,
            interactiveRects: [rect],
            topInset: 0
        )
    }

    var body: some View {
        ZStack(alignment: verticalAlignment) {
            Color.clear

            if isNotchFused {
                notchModeStage
            } else {
                nonNotchModeStage
            }
        }
        .frame(width: Self.stageWidth, height: Self.stageHeight, alignment: verticalAlignment)
        .preferredColorScheme(.dark)
        .onAppear {
            reportInteractiveGeometry()
        }
        .onChange(of: currentInteractiveGeometry) { _, newGeometry in
            onInteractiveGeometryChange(newGeometry)
        }
        .onChange(of: showSettings) { _, isOpen in
            settings.isSettingsPopoverOpen = isOpen
        }
    }

    private func reportInteractiveGeometry() {
        onInteractiveGeometryChange(currentInteractiveGeometry)
    }

    // MARK: - Notch Mode: Invisible Tucked Body + Floating Translucent Liquid Glass LED Pill

    private var notchModeStage: some View {
        let shape = RoundedRectangle(cornerRadius: notchCornerRadius, style: .continuous)

        return ZStack(alignment: .top) {
            // Invisible click/hover cradle tucked strictly inside the physical MacBook hardware notch
            // (so clicking or hovering the notch ALWAYS opens Beacon even when 0 sessions are running)
            MagneticDragSurface(
                callbacks: dragCallbacks,
                onClick: isVisuallyCompact ? {
                    settings.isHoverPeeking = false
                    settings.isCompact = false
                } : nil
            )
            .frame(width: notchWidth, height: notchHeight)

            // Single continuous Liquid Glass surface suspended smoothly 6pt beneath the hardware notch:
            // - 0 sessions + collapsed -> retracts invisibly INSIDE the hardware notch (0px on screen)
            // - N sessions + collapsed -> petite translucent Liquid Glass LED pill whose width matches LED count
            // - Expanded -> smoothly morphs in-place into the full translucent Liquid Glass console
            ZStack(alignment: .top) {
                MagneticDragSurface(
                    callbacks: dragCallbacks,
                    onClick: isVisuallyCompact ? {
                        settings.isHoverPeeking = false
                        settings.isCompact = false
                    } : nil
                )

                if isVisuallyCompact {
                    if !coordinator.sessions.isEmpty {
                        floatingLEDPillContent
                            .transition(.opacity)
                    }
                } else {
                    expandedConsoleView
                        .transition(.opacity)
                }
            }
            .frame(width: notchSurfaceWidth, height: notchSurfaceHeight)
            .liquidDropletSurface(
                shape: shape,
                tint: activeNotchGlassTint,
                interactive: isVisuallyCompact && !isNotchHiddenStandby,
                isCompactGlass: isVisuallyCompact
            )
            .shadow(
                color: Color.black.opacity(isNotchHiddenStandby ? 0.0 : (isVisuallyCompact ? 0.22 : 0.30)),
                radius: isVisuallyCompact ? 8 : 18,
                x: 0,
                y: isVisuallyCompact ? 3 : 8
            )
            .scaleEffect(
                x: isNotchHiddenStandby ? 0.72 : (settings.isDragging ? 1.02 : 1.0),
                y: isNotchHiddenStandby ? 0.65 : (settings.isDragging ? 0.985 : 1.0),
                anchor: .top
            )
            .opacity(isNotchHiddenStandby ? 0.0 : 1.0)
            .padding(.top, notchSurfaceTopOffset)
            .allowsHitTesting(!isNotchHiddenStandby)
            .animation(morphAnimation, value: isVisuallyCompact)
            .animation(morphAnimation, value: isNotchHiddenStandby)
            .animation(morphAnimation, value: notchSurfaceWidth)
            .animation(morphAnimation, value: notchSurfaceHeight)
            .animation(.spring(response: 0.24, dampingFraction: 0.76), value: settings.isDragging)
        }
    }

    /// Pure micro-LED capsule content inside the floating translucent Liquid Glass pill beneath the notch.
    private var floatingLEDPillContent: some View {
        let items = coordinator.sessions
        let directLimit = items.count > Self.maxDirectPillLEDs ? (Self.maxDirectPillLEDs - 1) : Self.maxDirectPillLEDs
        let visibleItems = Array(items.prefix(directLimit))
        let overflowCount = max(0, items.count - visibleItems.count)

        return HStack(spacing: -2) {
            ForEach(Array(visibleItems.enumerated()), id: \.element.id) { idx, item in
                HDRIndicatorView(
                    state: ledState(for: item.status),
                    hdrBoost: settings.hdrBoost,
                    phase: Float(idx) * 1.15,
                    readySince: item.readySince
                )
                .frame(width: 20, height: 20)
                .allowsHitTesting(false)
            }

            if overflowCount > 0 {
                Text("+\(overflowCount)")
                    .font(.system(size: 10, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(Color.white.opacity(0.66))
                    .padding(.leading, 4)
                    .padding(.trailing, 2)
                    .allowsHitTesting(false)
            }
        }
        .padding(.horizontal, 5)
        .frame(height: Self.notchPillHeight)
        .allowsHitTesting(false)
    }

    // MARK: - Non-Notch Mode (Top / Bottom / Floating Liquid Droplet)

    private var nonNotchModeStage: some View {
        let shadowOpacity: Double = {
            if #available(macOS 26.0, *) {
                return settings.adhesion > 0.5 ? 0.14 : 0.22
            } else {
                return settings.adhesion > 0.5 ? 0.30 : 0.40
            }
        }()

        return ZStack(alignment: verticalAlignment) {
            MagneticDragSurface(
                callbacks: dragCallbacks,
                onClick: isVisuallyCompact ? {
                    settings.isHoverPeeking = false
                    settings.isCompact = false
                } : nil
            )

            Group {
                if isVisuallyCompact {
                    nonNotchCompactPillView
                        .transition(.opacity)
                } else {
                    expandedConsoleView
                        .transition(.opacity)
                }
            }
            .padding(.horizontal, Self.earMargin)
        }
        .frame(width: nonNotchShapeWidth, height: nonNotchHeight)
        .liquidDropletSurface(
            shape: nonNotchIslandShape,
            tint: activeNonNotchGlassTint,
            interactive: isVisuallyCompact,
            isCompactGlass: isVisuallyCompact
        )
        .scaleEffect(
            x: settings.isDragging ? 1.02 : 1.0,
            y: settings.isDragging ? 0.985 : 1.0,
            anchor: settings.expandsUpward ? .bottom : .top
        )
        .shadow(
            color: Color.black.opacity(shadowOpacity),
            radius: isVisuallyCompact ? 9 : 16,
            x: 0,
            y: settings.adhesion > 0.5 ? 2 : (settings.expandsUpward ? -3 : 6)
        )
        .animation(morphAnimation, value: isVisuallyCompact)
        .animation(morphAnimation, value: nonNotchHeight)
        .animation(morphAnimation, value: nonNotchShapeWidth)
        .animation(.spring(response: 0.34, dampingFraction: 0.78), value: settings.adhesion)
        .animation(.spring(response: 0.24, dampingFraction: 0.76), value: settings.isDragging)
    }

    // MARK: - Expanded Console (Unified Apple Liquid Glass Craft)

    private var expandedConsoleView: some View {
        VStack(spacing: 0) {
            if settings.expandsUpward {
                if coordinator.sessions.isEmpty {
                    emptyStandbyRow
                } else {
                    sessionListBody
                }

                Rectangle()
                    .fill(Color.white.opacity(0.07))
                    .frame(height: 0.5)
                    .padding(.horizontal, 14)

                headerBar
            } else {
                headerBar

                Rectangle()
                    .fill(Color.white.opacity(0.07))
                    .frame(height: 0.5)
                    .padding(.horizontal, 14)

                if coordinator.sessions.isEmpty {
                    emptyStandbyRow
                } else {
                    sessionListBody
                }
            }
        }
    }

    private var headerBar: some View {
        ZStack {
            MagneticDragSurface(callbacks: dragCallbacks)

            HStack(spacing: 8) {
                Text("Beacon")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.88))
                    .lineLimit(1)
                    .fixedSize()
                    .allowsHitTesting(false)

                telemetrySummary
                    .allowsHitTesting(false)

                Spacer(minLength: 8)

                HStack(spacing: 2) {
                    HeaderIconButton(
                        systemName: settings.expandsUpward ? "chevron.down" : "chevron.up",
                        isActive: false,
                        helpText: isNotchFused ? "收起为刘海悬浮灯丸" : "收起为灵动水滴条",
                        action: onManualCollapse
                    )

                    HeaderIconButton(
                        systemName: "slider.horizontal.3",
                        isActive: showSettings,
                        helpText: "HDR 亮度与吸附设置",
                        action: { showSettings.toggle() }
                    )
                    .popover(isPresented: $showSettings, arrowEdge: settings.expandsUpward ? .bottom : .top) {
                        SettingsPopoverView(
                            settings: settings,
                            onDockToTopCenter: {
                                showSettings = false
                                onDockToTopCenter()
                            },
                            onDockToBottom: {
                                showSettings = false
                                onDockToBottom()
                            },
                            onQuit: onQuit
                        )
                    }
                }
            }
            .padding(.leading, 16)
            .padding(.trailing, 10)
        }
        .frame(height: Self.headerHeight)
    }

    @ViewBuilder
    private var telemetrySummary: some View {
        let ready = coordinator.readyCount
        let waiting = coordinator.waitingCount
        let running = coordinator.runningCount

        if ready == 0 && waiting == 0 && running == 0 {
            Text("待命")
                .font(.system(size: 11, weight: .regular))
                .foregroundStyle(Color.white.opacity(0.36))
                .lineLimit(1)
                .fixedSize()
        } else {
            HStack(spacing: 8) {
                if ready > 0 {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(Color(red: 0.28, green: 0.92, blue: 0.48))
                            .frame(width: 5, height: 5)
                        Text("\(ready) 完成")
                            .font(.system(size: 11, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(Color.white.opacity(0.76))
                    }
                    .lineLimit(1)
                    .fixedSize()
                }
                if waiting > 0 {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(Color(red: 0.98, green: 0.52, blue: 0.28))
                            .frame(width: 5, height: 5)
                        Text("\(waiting) 等待")
                            .font(.system(size: 11, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(Color.white.opacity(0.68))
                    }
                    .lineLimit(1)
                    .fixedSize()
                }
                if running > 0 {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(Color(red: 0.95, green: 0.68, blue: 0.24))
                            .frame(width: 5, height: 5)
                        Text("\(running) 运行")
                            .font(.system(size: 11, weight: .regular))
                            .monospacedDigit()
                            .foregroundStyle(Color.white.opacity(0.52))
                    }
                    .lineLimit(1)
                    .fixedSize()
                }
            }
        }
    }

    private var emptyStandbyRow: some View {
        ZStack {
            MagneticDragSurface(callbacks: dragCallbacks)

            HStack(spacing: 8) {
                HDRIndicatorView(state: .idle, hdrBoost: settings.hdrBoost, phase: 0, readySince: nil)
                    .frame(width: 28, height: 28)
                    .allowsHitTesting(false)

                Text("全部已读 · 等待会话运行")
                    .font(.system(size: 12, weight: .regular))
                    .foregroundStyle(Color.white.opacity(0.52))

                Spacer()

                Text("Codex · AGY")
                    .font(.system(size: 10.5, weight: .regular))
                    .foregroundStyle(Color.white.opacity(0.32))
            }
            .allowsHitTesting(false)
            .padding(.leading, 12)
            .padding(.trailing, 16)
        }
        .frame(height: Self.emptyRowHeight)
        .padding(.vertical, 4)
    }

    private var sessionListBody: some View {
        let items = coordinator.sessions
        let listContent = LazyVStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                SessionRowView(
                    item: item,
                    hdrBoost: settings.hdrBoost,
                    now: coordinator.lastRefresh,
                    dragCallbacks: dragCallbacks,
                    onOpen: { coordinator.openWorkbench(for: item) },
                    onSnooze: { coordinator.snooze(item) }
                )

                if index < items.count - 1 {
                    Rectangle()
                        .fill(Color.white.opacity(0.065))
                        .frame(height: 0.5)
                        .padding(.leading, 48)
                        .padding(.trailing, 16)
                }
            }
        }
        .padding(.vertical, 6)

        return Group {
            if items.count > Self.maxVisibleRows {
                ScrollView(.vertical, showsIndicators: false) {
                    listContent
                }
            } else {
                listContent
            }
        }
    }

    // MARK: - Compact Pill (Non-Notch / Bottom / Floating)

    private var nonNotchCompactPillView: some View {
        ZStack {
            MagneticDragSurface(
                callbacks: dragCallbacks,
                onClick: {
                    settings.isHoverPeeking = false
                    settings.isCompact = false
                }
            )

            HStack(spacing: 6) {
                if coordinator.sessions.isEmpty {
                    HDRIndicatorView(state: .idle, hdrBoost: settings.hdrBoost, phase: 0, readySince: nil)
                        .frame(width: 20, height: 20)
                        .allowsHitTesting(false)

                    Text("Beacon")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.62))
                        .lineLimit(1)
                        .fixedSize()
                        .allowsHitTesting(false)
                } else {
                    HStack(spacing: -2) {
                        ForEach(Array(coordinator.sessions.prefix(5).enumerated()), id: \.element.id) { idx, item in
                            HDRIndicatorView(
                                state: ledState(for: item.status),
                                hdrBoost: settings.hdrBoost,
                                phase: Float(idx) * 1.15,
                                readySince: item.readySince
                            )
                            .frame(width: 20, height: 20)
                            .allowsHitTesting(false)
                        }
                    }
                    .allowsHitTesting(false)

                    if coordinator.readyCount > 0 {
                        Text("\(coordinator.readyCount) 完成")
                            .font(.system(size: 11, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(Color.white.opacity(0.78))
                            .lineLimit(1)
                            .fixedSize()
                            .allowsHitTesting(false)
                    } else if coordinator.runningCount > 0 {
                        Text("\(coordinator.runningCount) 运行")
                            .font(.system(size: 11, weight: .regular))
                            .monospacedDigit()
                            .foregroundStyle(Color.white.opacity(0.56))
                            .lineLimit(1)
                            .fixedSize()
                            .allowsHitTesting(false)
                    }
                }

                Spacer(minLength: 4)

                Image(systemName: settings.expandsUpward ? "chevron.up" : "chevron.down")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.46))
                    .frame(width: 18, height: 18)
                    .allowsHitTesting(false)
            }
            .padding(.leading, 10)
            .padding(.trailing, 10)
        }
        .frame(height: Self.compactHeight)
    }

    private func ledState(for status: SessionStatus) -> LEDVisualState {
        switch status {
        case .ready: return .ready
        case .waiting: return .waiting
        case .running: return .running
        }
    }
}
