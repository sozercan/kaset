import AppKit
import QuartzCore
import simd

struct DeepColorMeshState: Equatable {
    var mesh: [SIMD4<Float>]
    var base: SIMD4<Float>
    var settle: Float
    var speed: Double

    init(theme: DeepColorTheme, frame: ArtworkPalette? = nil) {
        self.mesh = (frame.map(theme.liveMesh) ?? theme.mesh).map(Self.vector)
        self.base = Self.vector(theme.base)
        self.base.w = Float(theme.motion.relief)
        self.speed = theme.motion.speed
        self.settle = Float(theme.settle)
    }

    func mixed(with other: Self, progress: Float) -> Self {
        var result = self
        result.mesh = zip(self.mesh, other.mesh).map { simd_mix($0, $1, SIMD4(repeating: progress)) }
        result.base = simd_mix(self.base, other.base, SIMD4(repeating: progress))
        result.settle = simd_mix(self.settle, other.settle, progress)
        result.speed = simd_mix(self.speed, other.speed, Double(progress))
        return result
    }

    private static func vector(_ color: OKLabColor) -> SIMD4<Float> {
        SIMD4(Float(color.lightness), Float(color.greenRed), Float(color.blueYellow), 0)
    }
}

final class DeepColorMeshView: NSView {
    struct Transition {
        let from: DeepColorMeshState
        let to: DeepColorMeshState
        let start: CFTimeInterval

        static let duration: CFTimeInterval = 0.7

        func state(at time: CFTimeInterval) -> DeepColorMeshState {
            let linear = Float(min(max((time - self.start) / Self.duration, 0), 1))
            let remaining = 1 - linear
            return self.from.mixed(with: self.to, progress: 1 - remaining * remaining * remaining)
        }

        func isFinished(at time: CFTimeInterval) -> Bool {
            time - self.start >= Self.duration
        }
    }

    private static let resolution: CGFloat = 0.25
    private static let transitionFrameRate: Float = 60
    private static let phaseOffset: CFTimeInterval = 40

    var isFlowing = true {
        didSet { self.updateDisplayLink() }
    }

    private let metalLayer = CAMetalLayer()
    private var shader: DeepColorShader?
    private var transition: Transition?
    private var displayLink: CADisplayLink?
    private var flowTime = DeepColorMeshView.phaseOffset
    private var lastFrame: CFTimeInterval?
    private var isFramePending = false
    private var flowFrameRate = DeepColorTheme.Motion.calm.frameRate
    private var occlusionObserver: (any NSObjectProtocol)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        self.wantsLayer = true
        self.layerContentsRedrawPolicy = .never
        self.metalLayer.pixelFormat = DeepColorShader.pixelFormat
        self.metalLayer.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        self.metalLayer.isOpaque = true
        self.metalLayer.framebufferOnly = true
        self.metalLayer.contentsGravity = .resize
        Task { [weak self] in
            let shader = await DeepColorShader.shared()
            self?.start(with: shader)
        }
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        nil
    }

    override func makeBackingLayer() -> CALayer {
        self.metalLayer
    }

    override func hitTest(_: NSPoint) -> NSView? {
        nil
    }

    func show(_ theme: DeepColorTheme, frame: ArtworkPalette?) {
        let target = DeepColorMeshState(theme: theme, frame: frame)
        guard target != self.transition?.to else { return }
        let now = CACurrentMediaTime()
        let current = self.transition?.state(at: now) ?? target
        self.transition = Transition(from: current, to: target, start: now)
        self.metalLayer.backgroundColor = theme.base.nsColor.cgColor
        self.flowFrameRate = theme.motion.frameRate
        self.requestFrame()
    }

    override func layout() {
        super.layout()
        let size = CGSize(width: max((self.bounds.width * Self.resolution).rounded(), 1), height: max((self.bounds.height * Self.resolution).rounded(), 1))
        guard size != self.metalLayer.drawableSize else { return }
        self.metalLayer.drawableSize = size
        self.requestFrame()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let occlusionObserver {
            NotificationCenter.default.removeObserver(occlusionObserver)
        }
        self.occlusionObserver = nil
        self.displayLink?.invalidate()
        self.displayLink = nil
        guard let window else { return }
        self.occlusionObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: nil
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateDisplayLink() }
        }
        self.updateDisplayLink()
    }

    private func start(with shader: DeepColorShader?) {
        guard let shader else { return }
        self.shader = shader
        self.metalLayer.device = shader.device
        self.requestFrame()
    }

    private func requestFrame() {
        self.isFramePending = true
        self.updateDisplayLink()
    }

    private var needsFrames: Bool {
        guard self.shader != nil, self.transition != nil, let window, window.occlusionState.contains(.visible) else { return false }
        return self.isFlowing || self.isFramePending
    }

    private func updateDisplayLink() {
        guard self.needsFrames else {
            self.displayLink?.isPaused = true
            self.lastFrame = nil
            return
        }
        if self.displayLink == nil {
            let link = self.displayLink(target: self, selector: #selector(self.step))
            link.add(to: .main, forMode: .common)
            self.displayLink = link
        }
        self.updateFrameRate()
        self.displayLink?.isPaused = false
    }

    private func updateFrameRate() {
        let isChanging = self.transition.map { !$0.isFinished(at: CACurrentMediaTime()) } ?? false
        let rate = isChanging ? Self.transitionFrameRate : self.flowFrameRate
        guard self.displayLink?.preferredFrameRateRange.preferred != rate else { return }
        self.displayLink?.preferredFrameRateRange = CAFrameRateRange(minimum: rate / 2, maximum: rate, preferred: rate)
    }

    @objc private func step(_ link: CADisplayLink) {
        let now = link.timestamp
        if self.isFlowing, let lastFrame, let transition {
            self.flowTime += min(now - lastFrame, 0.2) * transition.state(at: now).speed
        }
        self.lastFrame = now
        let time = CACurrentMediaTime()
        let didRender = self.render(at: time)
        let isChanging = self.transition.map { !$0.isFinished(at: time) } ?? false
        self.isFramePending = isChanging || !didRender
        if self.needsFrames {
            self.updateFrameRate()
        } else {
            self.updateDisplayLink()
        }
    }

    private func render(at time: CFTimeInterval) -> Bool {
        guard let shader, let state = self.transition?.state(at: time), let drawable = self.metalLayer.nextDrawable() else { return false }
        let uniforms = DeepColorUniforms(
            base: state.base,
            mesh: state.mesh,
            size: SIMD2(Float(drawable.texture.width), Float(drawable.texture.height)),
            time: Float(self.flowTime),
            settle: state.settle
        )
        return shader.draw(uniforms, into: drawable.texture, presenting: drawable) != nil
    }
}
