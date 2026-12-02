import AppKit
import SwiftUI
import Combine

// MARK: - Fixed Click-Through Stage Hosting View

final class BeaconStageHostingView<Content: View>: NSHostingView<Content> {
    var interactiveSize: CGSize = CGSize(width: 266, height: 38)
    var expandsUpward: Bool = false

    override var mouseDownCanMoveWindow: Bool { false }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let hitW = interactiveSize.width
        let hitH = interactiveSize.height + 6
        let hitX = (bounds.width - hitW) * 0.5
        let hitY: CGFloat = expandsUpward ? 0 : (bounds.height - hitH)
        let activeRect = CGRect(x: hitX, y: hitY, width: hitW, height: hitH)

        guard activeRect.contains(point) else {
            return nil
        }
        return super.hitTest(point)
    }
}

// MARK: - Borderless Transparent Click-Through Stage Panel

final class BeaconHUDPanel: NSPanel {
    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )

        isFloatingPanel = true
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false // Shadow rendered along the organic LiquidIslandShape itself
        isMovable = false // Driven directly by our 60fps magnetic physics engine
        isMovableByWindowBackground = false
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = true
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        animationBehavior = .none
    }

    // Never allow AppKit to silently shove the transparent stage frame vertically when docked to edges
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

// MARK: - 2D Velocity-Aware Spring Animator (Apple Fluid Interfaces Physics)

@MainActor
private final class StageSpringAnimator {
    private var timer: Timer?
    private var pos: CGPoint = .zero
    private var vel: CGPoint = .zero
    private var target: CGPoint = .zero
    private var lastTick: CFTimeInterval = 0
    private var onUpdate: ((CGPoint) -> Void)?
    private var onComplete: (() -> Void)?

    private let response: CGFloat = 0.34
    private let dampingRatio: CGFloat = 0.78

    func cancel() {
        timer?.invalidate()
        timer = nil
        onUpdate = nil
        onComplete = nil
    }

    func animate(
        from start: CGPoint,
        to end: CGPoint,
        initialVelocity: CGPoint,
        onUpdate: @escaping (CGPoint) -> Void,
        onComplete: @escaping () -> Void
    ) {
        cancel()

        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            onUpdate(end)
            onComplete()
            return
        }

        self.pos = start
        self.target = end
        self.vel = initialVelocity
        self.onUpdate = onUpdate
        self.onComplete = onComplete
        self.lastTick = CACurrentMediaTime()

        let t = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.step()
            }
        }
        RunLoop.main.add(t, forMode: .common)
        self.timer = t
    }

    private func step() {
        let now = CACurrentMediaTime()
        let dt = CGFloat(min(0.032, max(0.004, now - lastTick)))
        lastTick = now

        let omega = (2.0 * .pi) / response
        let stiffness = omega * omega
        let damping = 2.0 * dampingRatio * omega

        // Semi-implicit Euler integration (stable & crisp for 60Hz UI springs)
        let dx = pos.x - target.x
        let dy = pos.y - target.y
        let ax = -stiffness * dx - damping * vel.x
        let ay = -stiffness * dy - damping * vel.y

        vel.x += ax * dt
        vel.y += ay * dt
        pos.x += vel.x * dt
        pos.y += vel.y * dt

        onUpdate?(pos)

        let distSq = (pos.x - target.x) * (pos.x - target.x) + (pos.y - target.y) * (pos.y - target.y)
        let speedSq = vel.x * vel.x + vel.y * vel.y
        if distSq < 0.25 && speedSq < 4.0 {
            let finalTarget = target
            let done = onComplete
            cancel()
            onUpdate?(finalTarget)
            done?()
        }
    }
}

// MARK: - App Delegate & Magnetic Liquid Island Controller

@MainActor
final class BeaconAppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let settings = AppSettings.shared
    private lazy var coordinator = SessionCoordinator(settings: settings)

    private var panel: BeaconHUDPanel!
    private var hostingView: BeaconStageHostingView<ConsolePanelView>!
    private var statusItem: NSStatusItem!
    private var cancellables: Set<AnyCancellable> = []

    private let springAnimator = StageSpringAnimator()

    // Live drag tracking state (all coordinates in global AppKit screen space)
    private var dragStartMouse: CGPoint = .zero
    private var dragStartDropletCenterX: CGFloat = 0
    private var dragStartDropletBottomY: CGFloat = 0
    private var dragStartDockEdge: DockEdge = .floating
    private var dragDetachedFromEdge: Bool = true
    private var currentInteractiveSize: CGSize = CGSize(width: 266, height: 38)

    private static let showPanelNotification = Notification.Name("com.martinwan.beacon.showPanel")

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Single-instance guard
        let myPID = ProcessInfo.processInfo.processIdentifier
        if let bundleId = Bundle.main.bundleIdentifier {
            let others = NSRunningApplication.runningApplications(withBundleIdentifier: bundleId)
                .filter { $0.processIdentifier != myPID }
            if !others.isEmpty {
                DistributedNotificationCenter.default().post(name: Self.showPanelNotification, object: nil)
                NSApp.terminate(nil)
                return
            }
        }

        NSApp.setActivationPolicy(.accessory)
        NSApp.appearance = NSAppearance(named: .darkAqua)

        DistributedNotificationCenter.default().addObserver(
            forName: Self.showPanelNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.panel?.orderFrontRegardless()
                self?.updateCurrentScreenHeadroom()
            }
        }

        setupPanel()
        setupStatusBar()
        bindSettingsAndTelemetry()

        coordinator.start()
        panel.orderFrontRegardless()
        updateCurrentScreenHeadroom()
    }

    func applicationWillTerminate(_ notification: Notification) {
        springAnimator.cancel()
        coordinator.stop()
    }

    // MARK: - Fixed Transparent Stage Setup

    private func setupPanel() {
        let stageSize = CGSize(width: ConsolePanelView.stageWidth, height: ConsolePanelView.stageHeight)
        let initialOrigin = computeInitialStageOrigin(stageSize: stageSize)

        let frame = NSRect(origin: initialOrigin, size: stageSize)
        panel = BeaconHUDPanel(contentRect: frame)
        panel.delegate = self

        let callbacks = DragInteractionCallbacks(
            onDragBegan: { [weak self] pt in self?.handleDragBegan(at: pt) },
            onDragChanged: { [weak self] pt in self?.handleDragChanged(to: pt) },
            onDragEnded: { [weak self] pt, vel in self?.handleDragEnded(at: pt, velocity: vel) }
        )

        let rootView = ConsolePanelView(
            coordinator: coordinator,
            settings: settings,
            dragCallbacks: callbacks,
            onInteractiveSizeChange: { [weak self] size in
                self?.updateInteractiveSize(size)
            },
            onDockToTopCenter: { [weak self] in
                self?.snapToEdge(.top, centerHorizontally: true)
            },
            onDockToBottom: { [weak self] in
                self?.snapToEdge(.bottom, centerHorizontally: false)
            },
            onQuit: {
                NSApp.terminate(nil)
            }
        )

        hostingView = BeaconStageHostingView(rootView: rootView)
        hostingView.sizingOptions = []
        hostingView.autoresizingMask = [.width, .height]
        hostingView.expandsUpward = settings.expandsUpward
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        panel.contentView = hostingView

        applyWindowBehavior()
    }

    private func updateInteractiveSize(_ size: CGSize) {
        currentInteractiveSize = size
        hostingView?.interactiveSize = size
        hostingView?.expandsUpward = settings.expandsUpward
    }

    /// Active docking bounds for a screen:
    /// - Bottom edge uses `screen.frame.minY` (true physical display bottom bezel) so the invisible full-width Dock reserve band never blocks the empty wings beside the Dock!
    /// - Top edge uses `screen.visibleFrame.maxY` (flush beneath the macOS menu bar).
    /// - Left/Right use `screen.frame.minX ... screen.frame.maxX`.
    private func dockBounds(for screen: NSScreen?) -> CGRect {
        guard let screen else {
            return CGRect(x: 0, y: 0, width: 1440, height: 875)
        }
        let f = screen.frame
        let vf = screen.visibleFrame
        let minY = f.minY
        let maxY = vf.maxY
        return CGRect(x: f.minX, y: minY, width: f.width, height: max(200, maxY - minY))
    }

    private func computeInitialStageOrigin(stageSize: CGSize) -> CGPoint {
        let defaultScreen = (NSScreen.main ?? NSScreen.screens.first)
        let bounds = dockBounds(for: defaultScreen)

        if let saved = settings.savedStagePlacement {
            let targetScreen = screenContaining(point: CGPoint(x: saved.centerX, y: saved.anchorY)) ?? defaultScreen
            let sb = dockBounds(for: targetScreen)
            let x = clampStageX(saved.centerX - stageSize.width * 0.5, on: sb)

            switch saved.dockEdge {
            case .top:
                settings.dockEdge = .top
                settings.expandsUpward = false
                settings.adhesion = 1.0
                return CGPoint(x: x, y: sb.maxY - stageSize.height)
            case .bottom:
                settings.dockEdge = .bottom
                settings.expandsUpward = true
                settings.adhesion = 1.0
                return CGPoint(x: x, y: sb.minY)
            case .floating:
                settings.dockEdge = .floating
                settings.expandsUpward = saved.expandsUpward
                settings.adhesion = 0.0
                let y = saved.expandsUpward
                    ? max(sb.minY, min(saved.anchorY, sb.maxY - 60))
                    : max(sb.minY + 60, min(saved.anchorY, sb.maxY)) - stageSize.height
                return CGPoint(x: x, y: y)
            }
        }

        // First launch: sleek Dynamic Island docked flush to top-center of main screen!
        settings.dockEdge = .top
        settings.expandsUpward = false
        settings.adhesion = 1.0
        let centerX = bounds.midX - stageSize.width * 0.5
        let topY = bounds.maxY - stageSize.height
        return CGPoint(x: round(centerX), y: round(topY))
    }

    // MARK: - Droplet <-> Stage Coordinate Mapping

    /// Returns the visible droplet's screen-space rectangle inside the fixed transparent stage.
    private func currentDropletScreenRect() -> CGRect {
        let stage = panel.frame
        let w = currentInteractiveSize.width
        let h = currentInteractiveSize.height
        let x = stage.midX - w * 0.5
        let y = settings.expandsUpward ? stage.minY : (stage.maxY - h)
        return CGRect(x: x, y: y, width: w, height: h)
    }

    /// Computes stage window origin so the visible droplet sits at `(centerX, bottomY)` given `expandsUpward`.
    private func stageOrigin(forDropletCenterX centerX: CGFloat, dropletBottomY: CGFloat, expandsUpward: Bool) -> CGPoint {
        let stageW = ConsolePanelView.stageWidth
        let stageH = ConsolePanelView.stageHeight
        let h = currentInteractiveSize.height
        let stageX = centerX - stageW * 0.5
        let stageY = expandsUpward ? dropletBottomY : (dropletBottomY + h - stageH)
        return CGPoint(x: stageX, y: stageY)
    }

    private func clampStageX(_ stageX: CGFloat, on vf: CGRect) -> CGFloat {
        let stageW = ConsolePanelView.stageWidth
        let bodyW = max(180, currentInteractiveSize.width - ConsolePanelView.earMargin * 2)
        let halfVisible = bodyW * 0.5
        let minStageX = vf.minX + halfVisible + 8 - stageW * 0.5
        let maxStageX = vf.maxX - halfVisible - 8 - stageW * 0.5
        return max(minStageX, min(stageX, maxStageX))
    }

    private func screenContaining(point: CGPoint) -> NSScreen? {
        if let exact = NSScreen.screens.first(where: { $0.frame.contains(point) }) {
            return exact
        }
        // Fallback: closest screen by center distance
        return NSScreen.screens.min(by: { a, b in
            hypot(a.frame.midX - point.x, a.frame.midY - point.y) <
            hypot(b.frame.midX - point.x, b.frame.midY - point.y)
        })
    }

    /// Seamlessly updates `expandsUpward` without moving the visible droplet by even a single pixel.
    private func setExpandsUpwardPreservingVisualPosition(_ newValue: Bool) {
        guard settings.expandsUpward != newValue else { return }
        let droplet = currentDropletScreenRect()
        let newOrigin = stageOrigin(
            forDropletCenterX: droplet.midX,
            dropletBottomY: droplet.minY,
            expandsUpward: newValue
        )
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        settings.expandsUpward = newValue
        hostingView?.expandsUpward = newValue
        panel.setFrameOrigin(newOrigin)
        CATransaction.commit()
    }

    // MARK: - Direct-Manipulation Magnetic Drag Physics

    private func handleDragBegan(at globalPoint: CGPoint) {
        // Interruptible: immediately cancel any in-flight spring from its live position!
        springAnimator.cancel()

        let droplet = currentDropletScreenRect()
        dragStartMouse = globalPoint
        dragStartDropletCenterX = droplet.midX
        dragStartDropletBottomY = droplet.minY
        dragStartDockEdge = settings.dockEdge
        dragDetachedFromEdge = (settings.dockEdge == .floating)
        settings.isDragging = true
    }

    private func handleDragChanged(to globalPoint: CGPoint) {
        let dx = globalPoint.x - dragStartMouse.x
        let dy = globalPoint.y - dragStartMouse.y

        var desiredCenterX = dragStartDropletCenterX + dx
        var desiredBottomY = dragStartDropletBottomY + dy
        let dropletH = currentInteractiveSize.height

        let screen = screenContaining(point: globalPoint) ?? panel.screen ?? NSScreen.main
        let vf = dockBounds(for: screen)

        // 1. Liquid Surface-Tension Peel when pulling away from a docked top/bottom edge
        if !dragDetachedFromEdge && settings.magneticSnap {
            let peelThreshold: CGFloat = 30.0
            let pullAway: CGFloat
            if dragStartDockEdge == .top {
                pullAway = max(0, -dy) // pulling downward away from top edge
            } else {
                pullAway = max(0, dy)  // pulling upward away from bottom edge
            }

            if pullAway < peelThreshold {
                // Progressive rubber-band tension (`apple-design` §9) while liquid neck stretches
                let resisted = Self.rubberband(overshoot: pullAway, dimension: 56, constant: 0.52)
                let edgeAnchorBottomY = (dragStartDockEdge == .top) ? (vf.maxY - dropletH) : vf.minY
                desiredBottomY = (dragStartDockEdge == .top)
                    ? (edgeAnchorBottomY - resisted)
                    : (edgeAnchorBottomY + resisted)
                settings.dockEdge = dragStartDockEdge
                settings.adhesion = max(0.22, 1.0 - (pullAway / peelThreshold) * 0.78)
                applyLiveDropletPosition(centerX: desiredCenterX, bottomY: desiredBottomY)
                return
            } else {
                // Surface tension breaks cleanly with a subtle tactile pop!
                dragDetachedFromEdge = true
                NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
            }
        }

        // 2. Live Magnetic Proximity Adhesion when approaching top or bottom bezel of ANY monitor
        let dropletTopY = desiredBottomY + dropletH
        let distToTop = vf.maxY - dropletTopY
        let distToBottom = desiredBottomY - vf.minY
        let magnetZone: CGFloat = 68.0

        if settings.magneticSnap && distToTop <= magnetZone && distToTop >= -36 {
            let proximity = max(0, min(1, 1.0 - max(0, distToTop) / magnetZone))
            let pullStrength = proximity * proximity
            // Gently pull droplet toward flush top edge as concave liquid ears emerge
            let snappedBottomY = vf.maxY - dropletH
            desiredBottomY = desiredBottomY + (snappedBottomY - desiredBottomY) * (pullStrength * 0.52)

            if settings.expandsUpward {
                setExpandsUpwardPreservingVisualPosition(false)
            }
            settings.dockEdge = .top
            settings.adhesion = proximity
        } else if settings.magneticSnap && distToBottom <= magnetZone && distToBottom >= -36 {
            let proximity = max(0, min(1, 1.0 - max(0, distToBottom) / magnetZone))
            let pullStrength = proximity * proximity
            let snappedBottomY = vf.minY
            desiredBottomY = desiredBottomY + (snappedBottomY - desiredBottomY) * (pullStrength * 0.52)

            if !settings.expandsUpward {
                setExpandsUpwardPreservingVisualPosition(true)
            }
            settings.dockEdge = .bottom
            settings.adhesion = proximity
        } else {
            settings.dockEdge = .floating
            settings.adhesion = 0.0
        }

        // Subtle horizontal center magnet while dragging near screen center (notch alignment)
        if settings.magneticSnap && abs(desiredCenterX - vf.midX) < 16 {
            desiredCenterX = desiredCenterX + (vf.midX - desiredCenterX) * 0.35
        }

        applyLiveDropletPosition(centerX: desiredCenterX, bottomY: desiredBottomY)
    }

    private func handleDragEnded(at globalPoint: CGPoint, velocity: CGPoint) {
        settings.isDragging = false

        let droplet = currentDropletScreenRect()
        let dropletH = droplet.height
        let screen = screenContaining(point: globalPoint) ?? panel.screen ?? NSScreen.main
        let vf = dockBounds(for: screen)

        // Apple Designing Fluid Interfaces momentum projection (`d = 0.990`)
        let projX = droplet.midX + Self.project(velocity: velocity.x, decelerationRate: 0.990)
        let projBottomY = droplet.minY + Self.project(velocity: velocity.y, decelerationRate: 0.990)
        let projTopY = projBottomY + dropletH

        let distToTopNow = vf.maxY - droplet.maxY
        let distToBottomNow = droplet.minY - vf.minY
        let distToTopProj = vf.maxY - projTopY
        let distToBottomProj = projBottomY - vf.minY

        let snapThreshold: CGFloat = 76.0
        let finalEdge: DockEdge
        let finalExpandsUpward: Bool
        let targetDropletBottomY: CGFloat

        if settings.magneticSnap && (distToTopNow < snapThreshold || distToTopProj < 42) && distToTopNow <= distToBottomNow {
            finalEdge = .top
            finalExpandsUpward = false
            targetDropletBottomY = vf.maxY - dropletH
        } else if settings.magneticSnap && (distToBottomNow < snapThreshold || distToBottomProj < 42) {
            finalEdge = .bottom
            finalExpandsUpward = true
            targetDropletBottomY = vf.minY
        } else {
            finalEdge = .floating
            // Clamp vertically inside visible screen with breathing margin
            let clampedBottom = max(vf.minY + 10, min(droplet.minY, vf.maxY - dropletH - 10))
            targetDropletBottomY = clampedBottom
            finalExpandsUpward = (clampedBottom - vf.minY) < (vf.maxY - (clampedBottom + dropletH))
        }

        // Horizontal target: magnetic snap to center (notch!) or left/right edges, else stay cleanly clamped
        let bodyW = max(180, currentInteractiveSize.width - ConsolePanelView.earMargin * 2)
        let halfBody = bodyW * 0.5
        let minCenterX = vf.minX + halfBody + 10
        let maxCenterX = vf.maxX - halfBody - 10
        var targetCenterX = max(minCenterX, min(projX, maxCenterX))

        if settings.magneticSnap {
            if abs(targetCenterX - vf.midX) < 42 {
                targetCenterX = vf.midX
            } else if abs(targetCenterX - minCenterX) < 28 {
                targetCenterX = minCenterX
            } else if abs(targetCenterX - maxCenterX) < 28 {
                targetCenterX = maxCenterX
            }
        }

        // Flip expansion alignment seamlessly BEFORE springing so the droplet never jumps
        setExpandsUpwardPreservingVisualPosition(finalExpandsUpward)

        let startOrigin = panel.frame.origin
        let endOrigin = stageOrigin(
            forDropletCenterX: targetCenterX,
            dropletBottomY: targetDropletBottomY,
            expandsUpward: finalExpandsUpward
        )

        settings.dockEdge = finalEdge
        settings.adhesion = (finalEdge == .floating) ? 0.0 : 1.0

        if finalEdge != .floating {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }

        let anchorY = finalExpandsUpward ? targetDropletBottomY : (targetDropletBottomY + dropletH)
        settings.saveStagePlacement(
            centerX: targetCenterX,
            anchorY: anchorY,
            dockEdge: finalEdge,
            expandsUpward: finalExpandsUpward
        )

        springAnimator.animate(
            from: startOrigin,
            to: endOrigin,
            initialVelocity: velocity,
            onUpdate: { [weak self] pt in
                self?.panel.setFrameOrigin(pt)
            },
            onComplete: { [weak self] in
                self?.updateCurrentScreenHeadroom()
            }
        )
    }

    private func applyLiveDropletPosition(centerX: CGFloat, bottomY: CGFloat) {
        let origin = stageOrigin(
            forDropletCenterX: centerX,
            dropletBottomY: bottomY,
            expandsUpward: settings.expandsUpward
        )
        panel.setFrameOrigin(origin)
        updateCurrentScreenHeadroom()
    }

    /// Programmatic magnetic snap (used by menu bar & Settings quick-dock buttons).
    func snapToEdge(_ edge: DockEdge, centerHorizontally: Bool) {
        springAnimator.cancel()

        let screen = panel.screen ?? NSScreen.main ?? NSScreen.screens.first
        let vf = dockBounds(for: screen)
        let droplet = currentDropletScreenRect()
        let expandsUp = (edge == .bottom)

        setExpandsUpwardPreservingVisualPosition(expandsUp)

        let bodyW = max(180, currentInteractiveSize.width - ConsolePanelView.earMargin * 2)
        let halfBody = bodyW * 0.5
        let targetCenterX = centerHorizontally
            ? vf.midX
            : max(vf.minX + halfBody + 10, min(droplet.midX, vf.maxX - halfBody - 10))
        let targetBottomY = (edge == .bottom) ? vf.minY : (vf.maxY - droplet.height)

        let startOrigin = panel.frame.origin
        let endOrigin = stageOrigin(
            forDropletCenterX: targetCenterX,
            dropletBottomY: targetBottomY,
            expandsUpward: expandsUp
        )

        settings.dockEdge = edge
        settings.adhesion = (edge == .floating) ? 0.0 : 1.0
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)

        let anchorY = expandsUp ? targetBottomY : (targetBottomY + droplet.height)
        settings.saveStagePlacement(
            centerX: targetCenterX,
            anchorY: anchorY,
            dockEdge: edge,
            expandsUpward: expandsUp
        )

        panel.orderFrontRegardless()
        springAnimator.animate(
            from: startOrigin,
            to: endOrigin,
            initialVelocity: .zero,
            onUpdate: { [weak self] pt in
                self?.panel.setFrameOrigin(pt)
            },
            onComplete: { [weak self] in
                self?.updateCurrentScreenHeadroom()
            }
        )
    }

    // MARK: - Apple Fluid Interfaces Math Helpers

    private static func rubberband(overshoot: CGFloat, dimension: CGFloat, constant: CGFloat) -> CGFloat {
        (overshoot * dimension * constant) / (dimension + constant * abs(overshoot))
    }

    private static func project(velocity: CGFloat, decelerationRate: CGFloat) -> CGFloat {
        (velocity / 1000.0) * decelerationRate / (1.0 - decelerationRate)
    }

    // MARK: - Screen & Window Behavior

    func windowDidChangeScreen(_ notification: Notification) {
        updateCurrentScreenHeadroom()
    }

    private func updateCurrentScreenHeadroom() {
        let screen = panel?.screen ?? NSScreen.main
        let headroom = max(1.0, screen?.maximumExtendedDynamicRangeColorComponentValue ?? 1.0)
        let potential = max(1.0, screen?.maximumPotentialExtendedDynamicRangeColorComponentValue ?? 1.0)
        settings.currentScreenEDRHeadroom = headroom
        settings.currentScreenPotentialEDR = potential
        settings.currentScreenName = screen?.localizedName ?? ""
    }

    private func applyWindowBehavior() {
        guard let panel else { return }
        // `.statusBar` level (25) sits cleanly above the Dock band (20) so the droplet can adhere flush to physical pixel 0 along the bottom edge
        panel.level = settings.alwaysOnTop ? .statusBar : .normal
        var behavior: NSWindow.CollectionBehavior = [.fullScreenAuxiliary, .stationary]
        if settings.allSpaces {
            behavior.insert(.canJoinAllSpaces)
        } else {
            behavior.insert(.moveToActiveSpace)
        }
        panel.collectionBehavior = behavior
    }

    // MARK: - Menu Bar Status Item

    private func setupStatusBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.target = self
            button.action = #selector(handleStatusBarClick(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            updateStatusBarIcon()
        }
    }

    private func updateStatusBarIcon() {
        guard let button = statusItem.button else { return }
        let ready = coordinator.readyCount
        let running = coordinator.runningCount

        button.image = makeMenuBarBadgeImage(readyCount: ready, runningCount: running)
        button.imagePosition = .imageOnly

        if ready > 0 {
            button.toolTip = "Beacon · \(ready) 个已完成未读"
        } else if running > 0 {
            button.toolTip = "Beacon · \(running) 个运行中"
        } else {
            button.toolTip = "Beacon · 等待 Codex / Antigravity 会话"
        }
    }

    private func makeMenuBarBadgeImage(readyCount: Int, runningCount: Int) -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size, flipped: false) { rect in
            let center = NSPoint(x: rect.midX, y: rect.midY)
            let ringRect = NSRect(x: center.x - 6.5, y: center.y - 6.5, width: 13, height: 13)
            let ring = NSBezierPath(ovalIn: ringRect)
            ring.lineWidth = 1.35

            if readyCount > 0 {
                NSColor(calibratedRed: 0.14, green: 0.92, blue: 0.38, alpha: 0.28).setFill()
                NSBezierPath(ovalIn: ringRect.insetBy(dx: -1.5, dy: -1.5)).fill()

                NSColor(calibratedRed: 0.16, green: 0.96, blue: 0.42, alpha: 1.0).setFill()
                NSBezierPath(ovalIn: NSRect(x: center.x - 4.2, y: center.y - 4.2, width: 8.4, height: 8.4)).fill()

                NSColor(calibratedRed: 0.55, green: 1.0, blue: 0.68, alpha: 0.85).setStroke()
                ring.stroke()
            } else if runningCount > 0 {
                NSColor.labelColor.withAlphaComponent(0.75).setStroke()
                ring.stroke()

                NSColor(calibratedRed: 0.96, green: 0.64, blue: 0.16, alpha: 1.0).setFill()
                NSBezierPath(ovalIn: NSRect(x: center.x - 3.1, y: center.y - 3.1, width: 6.2, height: 6.2)).fill()
            } else {
                NSColor.labelColor.withAlphaComponent(0.75).setStroke()
                ring.stroke()

                NSColor.labelColor.withAlphaComponent(0.45).setFill()
                NSBezierPath(ovalIn: NSRect(x: center.x - 2.0, y: center.y - 2.0, width: 4.0, height: 4.0)).fill()
            }

            return true
        }
        image.isTemplate = (readyCount == 0 && runningCount == 0)
        return image
    }

    @objc private func handleStatusBarClick(_ sender: NSStatusBarButton) {
        guard let event = NSApp.currentEvent else {
            togglePanelVisibility()
            return
        }

        if event.type == .rightMouseUp || event.modifierFlags.contains(.control) {
            showStatusBarMenu()
        } else {
            togglePanelVisibility()
        }
    }

    private func togglePanelVisibility() {
        if panel.isVisible {
            panel.orderOut(nil)
        } else {
            panel.orderFrontRegardless()
            updateCurrentScreenHeadroom()
        }
    }

    private func showStatusBarMenu() {
        let menu = NSMenu()

        let toggleTitle = panel.isVisible ? "隐藏悬浮指示台" : "显示悬浮指示台"
        let toggleItem = NSMenuItem(title: toggleTitle, action: #selector(menuTogglePanel), keyEquivalent: "")
        toggleItem.target = self
        menu.addItem(toggleItem)

        let compactTitle = settings.isCompact ? "展开会话列表" : "收起为灵动水滴条"
        let compactItem = NSMenuItem(title: compactTitle, action: #selector(menuToggleCompact), keyEquivalent: "")
        compactItem.target = self
        menu.addItem(compactItem)

        menu.addItem(.separator())

        let topItem = NSMenuItem(title: "吸附到顶部居中（灵动岛）", action: #selector(menuDockTop), keyEquivalent: "")
        topItem.target = self
        menu.addItem(topItem)

        let bottomItem = NSMenuItem(title: "吸附到屏幕底部（向上展开）", action: #selector(menuDockBottom), keyEquivalent: "")
        bottomItem.target = self
        menu.addItem(bottomItem)

        menu.addItem(.separator())

        let demoItem = NSMenuItem(
            title: settings.isDemoMode ? "关闭 HDR 绿灯预览" : "预览 HDR 绿灯效果",
            action: #selector(menuToggleDemo),
            keyEquivalent: ""
        )
        demoItem.target = self
        menu.addItem(demoItem)

        let pinItem = NSMenuItem(title: "始终置顶悬浮", action: #selector(menuTogglePin), keyEquivalent: "")
        pinItem.target = self
        pinItem.state = settings.alwaysOnTop ? .on : .off
        menu.addItem(pinItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "退出 Beacon", action: #selector(menuQuit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    @objc private func menuTogglePanel() { togglePanelVisibility() }
    @objc private func menuToggleCompact() { settings.isCompact.toggle() }
    @objc private func menuDockTop() { snapToEdge(.top, centerHorizontally: true) }
    @objc private func menuDockBottom() { snapToEdge(.bottom, centerHorizontally: false) }
    @objc private func menuToggleDemo() {
        settings.isDemoMode.toggle()
        if !panel.isVisible { panel.orderFrontRegardless() }
    }
    @objc private func menuTogglePin() { settings.alwaysOnTop.toggle() }
    @objc private func menuQuit() { NSApp.terminate(nil) }

    // MARK: - Bindings

    private func bindSettingsAndTelemetry() {
        coordinator.$sessions
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.updateStatusBarIcon()
            }
            .store(in: &cancellables)

        settings.$alwaysOnTop
            .combineLatest(settings.$allSpaces)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.applyWindowBehavior()
            }
            .store(in: &cancellables)
    }
}

// MARK: - Entry Point

@main
enum BeaconMain {
    static func main() {
        if CommandLine.arguments.contains("--dump") {
            let now = Date()
            let codex = CodexMonitor().poll(now: now, recencySeconds: 24 * 3600) ?? []
            let agy = AntigravityMonitor().poll(now: now, recencySeconds: 24 * 3600) ?? []
            let all = (codex + agy).sorted(by: SessionItem.sortOrder)

            print("Beacon Live Diagnostic (\(all.count) active/unread items in 24h):")
            for screen in NSScreen.screens {
                let name = screen.localizedName
                let edr = screen.maximumExtendedDynamicRangeColorComponentValue
                let potential = screen.maximumPotentialExtendedDynamicRangeColorComponentValue
                print(String(format: "  Display: %@ | currentEDR=%.2fx | potentialEDR=%.2fx", name, edr, potential))
            }
            for item in all {
                let statusLabel: String
                switch item.status {
                case .ready: statusLabel = "HDR_GREEN (DONE/UNREAD)"
                case .waiting: statusLabel = "WAITING"
                case .running: statusLabel = "RUNNING"
                }
                let proj = item.projectName ?? "-"
                print("  [\(statusLabel)] [\(item.workbench.displayName)] \(item.title) | project=\(proj) | \(item.formattedRelativeTime(relativeTo: now))")
            }
            return
        }

        let app = NSApplication.shared
        let delegate = BeaconAppDelegate()
        app.delegate = delegate
        app.run()
    }
}
