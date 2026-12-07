import SwiftUI
import AppKit
import Metal
import QuartzCore

enum LEDVisualState: Int32, Equatable {
    case ready = 0     // Blazing HDR luminous emerald green (Done & Unread)
    case waiting = 1   // Attention coral-amber pulse (Waiting for approval/input)
    case running = 2   // Calm SDR breathing warm amber (Actively executing)
    case idle = 3      // Unlit matte diode (All clear / resting)
}

// MARK: - Shared Metal Pipeline

private struct LEDUniforms {
    var time: Float
    var phase: Float
    var targetBoost: Float
    var maxEDR: Float
    var potentialEDR: Float
    var ignition: Float
    var mode: Int32
    var reduceMotion: Float
}

private final class HDRMetalContext {
    static let shared = HDRMetalContext()

    let device: MTLDevice?
    let commandQueue: MTLCommandQueue?
    let pipelineState: MTLRenderPipelineState?

    private init() {
        guard let device = MTLCreateSystemDefaultDevice(),
              let queue = device.makeCommandQueue() else {
            self.device = nil
            self.commandQueue = nil
            self.pipelineState = nil
            return
        }

        self.device = device
        self.commandQueue = queue

        do {
            let library = try device.makeLibrary(source: Self.shaderSource, options: nil)
            guard let vertexFn = library.makeFunction(name: "ledVertex"),
                  let fragmentFn = library.makeFunction(name: "ledFragment") else {
                self.pipelineState = nil
                return
            }

            let desc = MTLRenderPipelineDescriptor()
            desc.vertexFunction = vertexFn
            desc.fragmentFunction = fragmentFn
            desc.colorAttachments[0].pixelFormat = .rgba16Float
            desc.colorAttachments[0].isBlendingEnabled = false

            self.pipelineState = try device.makeRenderPipelineState(descriptor: desc)
        } catch {
            NSLog("[Beacon] Metal shader compilation failed: \(error)")
            self.pipelineState = nil
        }
    }

    private static let shaderSource = """
    #include <metal_stdlib>
    using namespace metal;

    struct VertexOut {
        float4 position [[position]];
        float2 uv;
    };

    struct LEDUniforms {
        float time;
        float phase;
        float targetBoost;
        float maxEDR;
        float potentialEDR;
        float ignition;
        int mode;
        float reduceMotion;
    };

    vertex VertexOut ledVertex(uint vid [[vertex_id]]) {
        const float2 positions[4] = {
            float2(-1.0, -1.0),
            float2( 1.0, -1.0),
            float2(-1.0,  1.0),
            float2( 1.0,  1.0)
        };
        const float2 uvs[4] = {
            float2(0.0, 1.0),
            float2(1.0, 1.0),
            float2(0.0, 0.0),
            float2(1.0, 0.0)
        };
        VertexOut out;
        out.position = float4(positions[vid], 0.0, 1.0);
        out.uv = uvs[vid];
        return out;
    }

    fragment float4 ledFragment(VertexOut in [[stage_in]],
                                constant LEDUniforms &u [[buffer(0)]]) {
        float2 p = in.uv * 2.0 - 1.0;
        float r = length(p);

        // Diode optical lens geometry (radius 0.29 -> razor-crisp jewel diode with clean halo room inside translucent glass)
        const float coreR = 0.29;
        float coreMask = 1.0 - smoothstep(coreR - 0.045, coreR + 0.030, r);
        float borderFade = smoothstep(1.0, 0.60, r);

        // Subtle optical recess shadow directly under diode cap so LEDs stay legible over bright Liquid Glass refractions
        float recessRing = (1.0 - smoothstep(coreR - 0.02, coreR + 0.11, r)) * (1.0 - coreMask);

        // Micro specular highlight on upper-left of diode cap
        float specD = length(p - float2(-0.082, -0.092));
        float capSpec = exp(-specD * specD * 105.0) * coreMask;

        // MODE 0: READY — TRUE HDR LUMINOUS EMERALD GREEN
        if (u.mode == 0) {
            // Emit full requested linear HDR luminance on EDR-capable displays (potentialEDR > 1.05)
            // so macOS WindowServer actively ramps the XDR backlight headroom above SDR 1.0.
            float ceiling = (u.potentialEDR > 1.05) ? max(u.maxEDR, min(u.potentialEDR, u.targetBoost)) : 1.0;
            float gain = max(1.0, min(ceiling, u.targetBoost));
            // Smooth one-shot ignition bloom when transitioning from running -> ready
            float ign = clamp(u.ignition, 0.0, 1.0);
            float flare = 1.0 + 0.55 * sin(ign * 3.14159265) * (1.0 - ign * 0.45);
            float effectiveGain = gain * flare;

            // Incandescent hot filament center inside pure Display P3 linear emerald
            float hot = exp(-r * r * 34.0);
            float3 emeraldP3 = float3(0.016, 1.00, 0.28);
            float3 hotMintP3 = float3(0.50, 1.00, 0.66);
            float3 bodyColor = mix(emeraldP3, hotMintP3, hot * 0.70 + capSpec * 0.30);

            // On SDR screens (potentialEDR <= 1.05), lift center slightly for maximum visual pop
            float sdrLift = (u.potentialEDR <= 1.05) ? 1.15 : 1.0;
            float3 coreRGB = bodyColor * (effectiveGain * sdrLift);

            // Optical bloom halo spilling softly onto translucent Liquid Glass
            float distFromRim = max(0.0, r - coreR * 0.68);
            float tightHalo = exp(-distFromRim * 5.8) * borderFade;
            float wideHalo = exp(-r * 2.90) * borderFade;

            float haloScale = (0.54 + 0.30 * min(effectiveGain, 4.5));
            float3 haloRGB = float3(0.012, 0.98, 0.26) * (tightHalo * 0.52 + wideHalo * 0.18) * haloScale;

            // Premultiplied HDR output for additive-like luminous compositing over translucent glass
            float3 rgb = coreRGB * coreMask + haloRGB * (1.0 - coreMask * 0.34);
            float alpha = clamp(coreMask + tightHalo * 0.40 + wideHalo * 0.12, 0.0, 1.0);
            return float4(rgb, alpha);
        }

        // MODE 1: WAITING — ATTENTION AMBER-CORAL PULSE
        if (u.mode == 1) {
            float wave = (u.reduceMotion > 0.5)
                ? 0.90
                : (0.48 + 0.52 * pow(0.5 + 0.5 * sin(u.time * 4.4 + u.phase), 1.6));
            float gain = max(1.0, min(u.maxEDR, min(u.targetBoost * 0.45, 1.8)));

            float hot = exp(-r * r * 30.0);
            float3 coral = float3(1.00, 0.32, 0.08);
            float3 warmCore = float3(1.00, 0.70, 0.36);
            float3 coreRGB = mix(coral, warmCore, hot * 0.65 + capSpec * 0.25) * (0.68 + 0.32 * wave) * gain;

            float distFromRim = max(0.0, r - coreR * 0.70);
            float halo = exp(-distFromRim * 6.0) * borderFade * wave;
            float3 haloRGB = coral * halo * 0.38 * gain;

            float3 rgb = coreRGB * coreMask + haloRGB * (1.0 - coreMask * 0.36);
            float alpha = clamp(coreMask + halo * 0.32 + recessRing * 0.18, 0.0, 1.0);
            return float4(rgb, alpha);
        }

        // MODE 2: RUNNING — CALM SUBDUED SDR BREATHING AMBER
        if (u.mode == 2) {
            float breath = (u.reduceMotion > 0.5)
                ? 0.82
                : (0.46 + 0.54 * (0.5 + 0.5 * sin(u.time * 2.8 + u.phase)));

            float hot = exp(-r * r * 28.0);
            float3 amber = float3(0.98, 0.58, 0.10);
            float3 gold = float3(1.00, 0.84, 0.42);
            float3 coreRGB = mix(amber, gold, hot * 0.55 + capSpec * 0.28) * (0.52 + 0.48 * breath);

            float distFromRim = max(0.0, r - coreR * 0.72);
            float halo = exp(-distFromRim * 6.4) * borderFade * breath;
            float3 haloRGB = amber * halo * 0.24;

            float3 rgb = coreRGB * coreMask + haloRGB * (1.0 - coreMask * 0.40);
            float alpha = clamp(coreMask * (0.86 + 0.14 * breath) + halo * 0.20 + recessRing * 0.22, 0.0, 1.0);
            return float4(rgb, alpha);
        }

        // MODE 3: IDLE — UNLIT MATTE TITANIUM DIODE
        float rimRing = smoothstep(coreR - 0.06, coreR - 0.01, r) * coreMask;
        float3 body = float3(0.18, 0.20, 0.23) + float3(0.14, 0.16, 0.19) * (rimRing * 0.5 + capSpec * 0.4);
        float alpha = coreMask * 0.78;
        return float4(body * alpha, alpha);
    }
    """
}

// MARK: - Shared Low-Power Coalesced Animation Clock

@MainActor
private final class LEDAnimationClock {
    static let shared = LEDAnimationClock()

    private var observers = NSHashTable<HDRLEDNSView>.weakObjects()
    private var timer: Timer?

    func register(_ view: HDRLEDNSView) {
        observers.add(view)
        ensureTimerRunning()
    }

    func unregister(_ view: HDRLEDNSView) {
        observers.remove(view)
        if observers.allObjects.isEmpty {
            timer?.invalidate()
            timer = nil
        }
    }

    private func ensureTimerRunning() {
        guard timer == nil else { return }
        // Single coalesced 18 FPS clock shared across all animated LEDs -> ultra-low CPU & smooth breathing
        let t = Timer(timeInterval: 1.0 / 18.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.tick()
            }
        }
        t.tolerance = 0.012
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func tick() {
        let active = observers.allObjects
        if active.isEmpty {
            timer?.invalidate()
            timer = nil
            return
        }
        let nowMediaTime = Float(CACurrentMediaTime().truncatingRemainder(dividingBy: 10000.0))
        let nowDate = Date()
        for view in active {
            view.clockTick(mediaTime: nowMediaTime, nowDate: nowDate)
        }
    }
}

// MARK: - Native CAMetalLayer NSView

final class HDRLEDNSView: NSView {
    private let metalContext = HDRMetalContext.shared
    private var metalLayer: CAMetalLayer?

    private var state: LEDVisualState = .idle
    private var targetBoost: Float = 4.2
    private var phase: Float = 0
    private var readySince: Date?

    private var cachedEDRCurrent: Float = 1.0
    private var cachedEDRPotential: Float = 1.0
    private var cachedReduceMotion: Float = 0.0
    private var isClockRegistered = false

    private var screenObserver: NSObjectProtocol?
    private var paramsObserver: NSObjectProtocol?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupLayer()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setupLayer()
    }

    deinit {
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
        if let paramsObserver { NotificationCenter.default.removeObserver(paramsObserver) }
    }

    override func makeBackingLayer() -> CALayer {
        let layer = CAMetalLayer()
        configureMetalLayer(layer)
        self.metalLayer = layer
        return layer
    }

    private func setupLayer() {
        wantsLayer = true
        if let existing = layer as? CAMetalLayer {
            configureMetalLayer(existing)
            self.metalLayer = existing
        }

        paramsObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.handleDisplayChange()
        }
    }

    private func configureMetalLayer(_ layer: CAMetalLayer) {
        layer.device = metalContext.device
        layer.pixelFormat = .rgba16Float
        layer.colorspace = CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3)
        layer.wantsExtendedDynamicRangeContent = true
        layer.isOpaque = false
        layer.backgroundColor = NSColor.clear.cgColor
        layer.framebufferOnly = true
        layer.allowsNextDrawableTimeout = false
        layer.contentsScale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()

        if let screenObserver {
            NotificationCenter.default.removeObserver(screenObserver)
            self.screenObserver = nil
        }

        if let window {
            screenObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.didChangeScreenNotification,
                object: window,
                queue: .main
            ) { [weak self] _ in
                self?.handleDisplayChange()
            }
        }

        handleDisplayChange()
        updateAnimationRegistration()
    }

    override func layout() {
        super.layout()
        updateDrawableMetrics()
        renderFrame(mediaTime: Float(CACurrentMediaTime().truncatingRemainder(dividingBy: 10000.0)), nowDate: Date())
    }

    func update(state: LEDVisualState, targetBoost: Double, phase: Float, readySince: Date?) {
        let changed = self.state != state
            || abs(self.targetBoost - Float(targetBoost)) > 0.01
            || self.readySince != readySince

        self.state = state
        self.targetBoost = Float(targetBoost)
        self.phase = phase
        self.readySince = readySince

        if changed {
            updateAnimationRegistration()
            renderFrame(mediaTime: Float(CACurrentMediaTime().truncatingRemainder(dividingBy: 10000.0)), nowDate: Date())
        }
    }

    private func handleDisplayChange() {
        updateDrawableMetrics()
        let screen = window?.screen ?? NSScreen.main
        let headroom = max(1.0, screen?.maximumExtendedDynamicRangeColorComponentValue ?? 1.0)
        let potential = max(1.0, screen?.maximumPotentialExtendedDynamicRangeColorComponentValue ?? 1.0)
        let name = screen?.localizedName ?? ""

        cachedEDRCurrent = Float(headroom)
        cachedEDRPotential = Float(potential)
        cachedReduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 1.0 : 0.0

        Task { @MainActor in
            let s = AppSettings.shared
            if abs(s.currentScreenEDRHeadroom - headroom) > 0.05 {
                s.currentScreenEDRHeadroom = headroom
            }
            if abs(s.currentScreenPotentialEDR - potential) > 0.05 {
                s.currentScreenPotentialEDR = potential
            }
            if s.currentScreenName != name {
                s.currentScreenName = name
            }
        }
        renderFrame(mediaTime: Float(CACurrentMediaTime().truncatingRemainder(dividingBy: 10000.0)), nowDate: Date())
    }

    private func updateDrawableMetrics() {
        guard let metalLayer else { return }
        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0
        metalLayer.contentsScale = scale
        let w = max(1, Int(round(bounds.width * scale)))
        let h = max(1, Int(round(bounds.height * scale)))
        if Int(metalLayer.drawableSize.width) != w || Int(metalLayer.drawableSize.height) != h {
            metalLayer.drawableSize = CGSize(width: w, height: h)
        }
    }

    private func currentIgnitionProgress(nowDate: Date) -> Float? {
        guard state == .ready, let readySince else { return nil }
        let elapsed = nowDate.timeIntervalSince(readySince)
        let duration = 0.85
        if elapsed >= 0 && elapsed < duration {
            return Float(elapsed / duration)
        }
        return nil
    }

    private func needsAnimation(nowDate: Date = Date()) -> Bool {
        guard window != nil, cachedReduceMotion < 0.5 else { return false }
        if state == .running || state == .waiting {
            return true
        }
        if state == .ready && currentIgnitionProgress(nowDate: nowDate) != nil {
            return true
        }
        return false
    }

    private func updateAnimationRegistration(nowDate: Date = Date()) {
        let shouldAnimate = needsAnimation(nowDate: nowDate)
        if shouldAnimate && !isClockRegistered {
            isClockRegistered = true
            LEDAnimationClock.shared.register(self)
        } else if !shouldAnimate && isClockRegistered {
            isClockRegistered = false
            LEDAnimationClock.shared.unregister(self)
        }
    }

    fileprivate func clockTick(mediaTime: Float, nowDate: Date) {
        renderFrame(mediaTime: mediaTime, nowDate: nowDate)
        if !needsAnimation(nowDate: nowDate) {
            updateAnimationRegistration(nowDate: nowDate)
        }
    }

    private func renderFrame(mediaTime: Float, nowDate: Date) {
        guard let metalLayer,
              bounds.width > 0, bounds.height > 0,
              metalLayer.drawableSize.width > 0,
              let pipeline = metalContext.pipelineState,
              let queue = metalContext.commandQueue else {
            return
        }

        guard let drawable = metalLayer.nextDrawable() else { return }

        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = drawable.texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)

        guard let cmdBuf = queue.makeCommandBuffer(),
              let encoder = cmdBuf.makeRenderCommandEncoder(descriptor: pass) else {
            return
        }

        var uniforms = LEDUniforms(
            time: mediaTime,
            phase: phase,
            targetBoost: targetBoost,
            maxEDR: cachedEDRCurrent,
            potentialEDR: cachedEDRPotential,
            ignition: currentIgnitionProgress(nowDate: nowDate) ?? 1.0,
            mode: state.rawValue,
            reduceMotion: cachedReduceMotion
        )

        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<LEDUniforms>.stride, index: 0)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        encoder.endEncoding()

        cmdBuf.present(drawable)
        cmdBuf.commit()
    }
}

// MARK: - SwiftUI Bridge

struct HDRIndicatorView: NSViewRepresentable {
    let state: LEDVisualState
    let hdrBoost: Double
    let phase: Float
    let readySince: Date?

    func makeNSView(context: Context) -> HDRLEDNSView {
        let view = HDRLEDNSView(frame: .zero)
        view.update(state: state, targetBoost: hdrBoost, phase: phase, readySince: readySince)
        return view
    }

    func updateNSView(_ nsView: HDRLEDNSView, context: Context) {
        nsView.update(state: state, targetBoost: hdrBoost, phase: phase, readySince: readySince)
    }
}
