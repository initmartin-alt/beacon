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
        // Clamp extreme trackpad spikes cleanly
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

// MARK: - Liquid Droplet Dynamic Island Console

struct ConsolePanelView: View {
    @ObservedObject var coordinator: SessionCoordinator
    @ObservedObject var settings: AppSettings
    let dragCallbacks: DragInteractionCallbacks
    let onInteractiveSizeChange: (CGSize) -> Void
    let onDockToTopCenter: () -> Void
    let onDockToBottom: () -> Void
    let onQuit: () -> Void

    @State private var showSettings = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    // Fixed transparent stage dimensions — the NSWindow NEVER resizes on expand/collapse,
    // making upward/downward drift physically impossible.
    // 72pt horizontal padding past the 336pt body (57pt past ear tips) & 80pt+ vertical padding guarantee
    // the full Liquid Glass + ambient shadow feathers smoothly to 0% alpha with zero box clipping on pure white.
    static let stageWidth: CGFloat = 480
    static let stageHeight: CGFloat = 520
    static let earMargin: CGFloat = 15

    static let expandedBodyWidth: CGFloat = 336
    static let compactIdleBodyWidth: CGFloat = 178
    static let compactActiveBodyWidth: CGFloat = 236
    static let compactHeight: CGFloat = 38

    private static let headerHeight: CGFloat = 36
    private static let rowHeight: CGFloat = 44
    private static let emptyRowHeight: CGFloat = 46
    private static let maxVisibleRows: Int = 7

    private var dropletBodyWidth: CGFloat {
        if settings.isCompact {
            return coordinator.sessions.isEmpty ? Self.compactIdleBodyWidth : Self.compactActiveBodyWidth
        }
        return Self.expandedBodyWidth
    }

    private var dropletShapeWidth: CGFloat {
        dropletBodyWidth + Self.earMargin * 2
    }

    private var dropletHeight: CGFloat {
        if settings.isCompact {
            return Self.compactHeight
        }
        let count = coordinator.sessions.count
        if count == 0 {
            return Self.headerHeight + 1 + Self.emptyRowHeight + 8
        }
        let visibleCount = min(count, Self.maxVisibleRows)
        return Self.headerHeight + 1 + CGFloat(visibleCount) * Self.rowHeight + 10
    }

    private var islandCornerRadius: CGFloat {
        settings.isCompact ? 19 : 24
    }

    private var islandShape: LiquidIslandShape {
        LiquidIslandShape(
            dockEdge: settings.dockEdge,
            adhesion: settings.adhesion,
            cornerRadius: islandCornerRadius,
            earRadius: Self.earMargin
        )
    }

    private var hasReady: Bool {
        coordinator.readyCount > 0
    }

    /// Deep obsidian liquid glass tint with subtle emerald ambient refraction when any session is ready/unread.
    private var glassTint: Color {
        if hasReady {
            return Color(red: 0.025, green: 0.075, blue: 0.045).opacity(0.74)
        }
        return Color(red: 0.035, green: 0.040, blue: 0.052).opacity(0.76)
    }

    /// Apple Dynamic Island elastic spring (or crisp fade when Reduce Motion is enabled).
    private var morphAnimation: Animation {
        reduceMotion
            ? .easeOut(duration: 0.16)
            : .spring(response: 0.40, dampingFraction: 0.78)
    }

    private var verticalAlignment: Alignment {
        settings.expandsUpward ? .bottom : .top
    }

    private var ambientShadowOpacity: Double {
        if #available(macOS 26.0, *) {
            // Native Liquid Glass already draws optical depth; keep supplemental shadow ultra-subtle
            return settings.adhesion > 0.5 ? 0.10 : 0.18
        } else {
            return settings.adhesion > 0.5 ? 0.32 : 0.42
        }
    }

    private var ambientShadowRadius: CGFloat {
        if settings.isCompact { return 8 }
        return settings.adhesion > 0.5 ? 10 : 14
    }

    private var ambientShadowYOffset: CGFloat {
        if settings.adhesion > 0.5 { return 0 }
        return settings.expandsUpward ? -2 : 4
    }

    var body: some View {
        ZStack(alignment: verticalAlignment) {
            Color.clear

            islandChassis
                .frame(width: dropletShapeWidth, height: dropletHeight)
                .scaleEffect(
                    x: settings.isDragging ? 1.022 : 1.0,
                    y: settings.isDragging ? 0.985 : 1.0,
                    anchor: settings.expandsUpward ? .bottom : .top
                )
                .shadow(
                    color: Color.black.opacity(ambientShadowOpacity),
                    radius: ambientShadowRadius,
                    x: 0,
                    y: ambientShadowYOffset
                )
                .animation(morphAnimation, value: settings.isCompact)
                .animation(morphAnimation, value: dropletHeight)
                .animation(morphAnimation, value: dropletBodyWidth)
                .animation(.spring(response: 0.34, dampingFraction: 0.76), value: settings.adhesion)
                .animation(.spring(response: 0.24, dampingFraction: 0.75), value: settings.isDragging)
        }
        .frame(width: Self.stageWidth, height: Self.stageHeight, alignment: verticalAlignment)
        .preferredColorScheme(.dark)
        .onAppear {
            reportInteractiveSize()
        }
        .onChange(of: dropletShapeWidth) { _, _ in reportInteractiveSize() }
        .onChange(of: dropletHeight) { _, _ in reportInteractiveSize() }
        .onChange(of: settings.expandsUpward) { _, _ in reportInteractiveSize() }
    }

    private func reportInteractiveSize() {
        onInteractiveSizeChange(CGSize(width: dropletShapeWidth, height: dropletHeight))
    }

    // MARK: - Liquid Droplet Chassis

    private var islandChassis: some View {
        ZStack(alignment: verticalAlignment) {
            // Full-surface drag layer inside the droplet body
            MagneticDragSurface(
                callbacks: dragCallbacks,
                onClick: settings.isCompact ? { settings.isCompact = false } : nil
            )

            Group {
                if settings.isCompact {
                    compactPillView
                        .transition(.opacity.combined(with: .scale(scale: 0.94, anchor: settings.expandsUpward ? .bottom : .top)))
                } else {
                    expandedConsoleView
                        .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: settings.expandsUpward ? .bottom : .top)))
                }
            }
            .padding(.horizontal, Self.earMargin)
        }
        .frame(width: dropletShapeWidth, height: dropletHeight)
        .liquidDropletSurface(shape: islandShape, tint: glassTint, interactive: settings.isCompact)
        .overlay(
            // Optical Fresnel droplet specular rim
            islandShape
                .strokeBorder(
                    LinearGradient(
                        colors: rimGradientColors,
                        startPoint: settings.expandsUpward ? .top : .bottom,
                        endPoint: settings.expandsUpward ? .bottom : .top
                    ),
                    lineWidth: 0.85
                )
                .allowsHitTesting(false)
        )
    }

    private var rimGradientColors: [Color] {
        if hasReady {
            return [
                Color(red: 0.38, green: 1.0, blue: 0.56).opacity(0.36),
                Color.white.opacity(0.14),
                Color.white.opacity(0.05)
            ]
        }
        return [
            Color.white.opacity(0.26),
            Color.white.opacity(0.10),
            Color.white.opacity(0.03)
        ]
    }

    // MARK: - Expanded Console

    private var expandedConsoleView: some View {
        VStack(spacing: 0) {
            if settings.expandsUpward {
                // Docked at bottom: session list blooms UPWARD above the anchored bottom control bar
                if coordinator.sessions.isEmpty {
                    emptyStandbyRow
                } else {
                    sessionListBody
                }

                Rectangle()
                    .fill(Color.white.opacity(0.075))
                    .frame(height: 0.5)
                    .padding(.horizontal, 12)

                headerBar
            } else {
                // Docked at top: control bar anchored flush at top edge, session list unfolds DOWNWARD
                headerBar

                Rectangle()
                    .fill(Color.white.opacity(0.075))
                    .frame(height: 0.5)
                    .padding(.horizontal, 12)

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
                // Subtle liquid edge-dock indicator dot / brand wordmark
                HStack(spacing: 5) {
                    if settings.dockEdge != .floating {
                        Capsule()
                            .fill(hasReady ? Color(red: 0.32, green: 0.96, blue: 0.50).opacity(0.8) : Color.white.opacity(0.28))
                            .frame(width: 14, height: 3)
                    }

                    Text("BEACON")
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .tracking(1.3)
                        .foregroundStyle(Color(white: 0.62))
                }
                .allowsHitTesting(false)

                telemetrySummary
                    .allowsHitTesting(false)

                Spacer(minLength: 4)

                // Collapse to Dynamic Island compact pill
                Button {
                    settings.isCompact = true
                } label: {
                    Image(systemName: settings.expandsUpward ? "chevron.down" : "chevron.up")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Color(white: 0.62))
                        .frame(width: 24, height: 24)
                        .background(Color.white.opacity(0.06), in: Circle())
                }
                .buttonStyle(.plain)
                .help("收起为灵动水滴条")

                // Settings popover
                Button {
                    showSettings.toggle()
                } label: {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(showSettings ? Color(white: 0.96) : Color(white: 0.62))
                        .frame(width: 24, height: 24)
                        .background(
                            showSettings ? Color.white.opacity(0.14) : Color.white.opacity(0.06),
                            in: Circle()
                        )
                }
                .buttonStyle(.plain)
                .help("HDR 亮度与灵动岛吸附设置")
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
            .padding(.leading, 14)
            .padding(.trailing, 10)
        }
        .frame(height: Self.headerHeight)
    }

    @ViewBuilder
    private var telemetrySummary: some View {
        let ready = coordinator.readyCount
        let running = coordinator.runningCount
        let waiting = coordinator.waitingCount

        if ready == 0 && running == 0 && waiting == 0 {
            Text("STANDBY")
                .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                .foregroundStyle(Color(white: 0.42))
        } else {
            HStack(spacing: 6) {
                if ready > 0 {
                    Text("\(ready) DONE")
                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(Color(red: 0.36, green: 0.98, blue: 0.54))
                }
                if waiting > 0 {
                    Text("\(waiting) WAIT")
                        .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(Color(red: 0.98, green: 0.50, blue: 0.24))
                }
                if running > 0 {
                    Text("\(running) RUN")
                        .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(Color(red: 0.92, green: 0.68, blue: 0.28))
                }
            }
        }
    }

    private var emptyStandbyRow: some View {
        ZStack {
            MagneticDragSurface(callbacks: dragCallbacks)

            HStack(spacing: 8) {
                HDRIndicatorView(state: .idle, hdrBoost: settings.hdrBoost, phase: 0, readySince: nil)
                    .frame(width: 26, height: 26)
                    .allowsHitTesting(false)

                Text("全部已读 · 等待会话运行")
                    .font(.system(size: 11.5, weight: .regular))
                    .foregroundStyle(Color(white: 0.50))

                Spacer()

                Text("Codex · AGY")
                    .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(Color(white: 0.36))
            }
            .allowsHitTesting(false)
            .padding(.leading, 10)
            .padding(.trailing, 14)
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
                        .fill(Color.white.opacity(0.06))
                        .frame(height: 0.5)
                        .padding(.leading, 44)
                        .padding(.trailing, 14)
                }
            }
        }
        .padding(.vertical, 5)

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

    // MARK: - Compact Dynamic Island Pill

    private var compactPillView: some View {
        ZStack {
            MagneticDragSurface(
                callbacks: dragCallbacks,
                onClick: { settings.isCompact = false }
            )

            HStack(spacing: 6) {
                if coordinator.sessions.isEmpty {
                    HDRIndicatorView(state: .idle, hdrBoost: settings.hdrBoost, phase: 0, readySince: nil)
                        .frame(width: 22, height: 22)
                        .allowsHitTesting(false)

                    Text("STANDBY")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .tracking(0.8)
                        .foregroundStyle(Color(white: 0.52))
                        .allowsHitTesting(false)
                } else {
                    HStack(spacing: -3) {
                        ForEach(Array(coordinator.sessions.prefix(5).enumerated()), id: \.element.id) { idx, item in
                            HDRIndicatorView(
                                state: item.status == .ready ? .ready : (item.status == .waiting ? .waiting : .running),
                                hdrBoost: settings.hdrBoost,
                                phase: Float(idx) * 1.15,
                                readySince: item.readySince
                            )
                            .frame(width: 22, height: 22)
                            .allowsHitTesting(false)
                        }
                    }
                    .allowsHitTesting(false)

                    telemetrySummary
                        .allowsHitTesting(false)
                }

                Spacer(minLength: 4)

                Image(systemName: settings.expandsUpward ? "chevron.up" : "chevron.down")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(Color(white: 0.58))
                    .frame(width: 20, height: 20)
                    .allowsHitTesting(false)
            }
            .padding(.leading, 10)
            .padding(.trailing, 10)
        }
        .frame(height: Self.compactHeight)
    }
}
