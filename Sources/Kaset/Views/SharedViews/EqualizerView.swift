import AppKit
import SwiftUI

struct NowPlayingIndicator: View {
    var isPlaying: Bool
    var size: CGFloat = 16

    var body: some View {
        Group {
            if self.isPlaying {
                EqualizerView()
            } else {
                Image(systemName: "speaker.fill").font(.system(size: self.size * 0.7)).foregroundStyle(.secondary)
            }
        }
        .frame(width: self.size, height: self.size)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(localized: "Now Playing"))
    }
}

struct EqualizerView: NSViewRepresentable {
    var color: NSColor?

    func makeNSView(context _: Context) -> EqualizerBarsView {
        EqualizerBarsView()
    }

    func updateNSView(_ view: EqualizerBarsView, context: Context) {
        view.reduceMotion = context.environment.accessibilityReduceMotion
        view.color = self.color ?? context.environment.deepColorTheme?.accent.nsColor ?? PackageResourceLookup.brandAccentNSColor
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView _: EqualizerBarsView, context _: Context) -> CGSize? {
        CGSize(width: EqualizerBarsView.contentWidth, height: proposal.height ?? 10)
    }
}

final class EqualizerBarsView: NSView {
    private struct Bar {
        let duration: TimeInterval
        let peak: CGFloat
    }

    private struct LayoutState: Equatable {
        let size: CGSize
        let reduceMotion: Bool
        let isWindowVisible: Bool
    }

    private static let bars = [Bar(duration: 0.4, peak: 0.9), Bar(duration: 0.5, peak: 1.0), Bar(duration: 0.35, peak: 0.75)]
    private static let barWidth: CGFloat = 3
    private static let spacing: CGFloat = 2
    static let contentWidth = CGFloat(bars.count) * barWidth + CGFloat(bars.count - 1) * spacing

    var reduceMotion = false {
        didSet {
            if self.reduceMotion != oldValue {
                self.needsLayout = true
            }
        }
    }

    var color = PackageResourceLookup.brandAccentNSColor {
        didSet {
            if self.color != oldValue {
                self.needsDisplay = true
            }
        }
    }

    private let layers = EqualizerBarsView.bars.map { _ in CALayer() }
    private var laidOut: LayoutState?
    private var occlusionObserver: (any NSObjectProtocol)?

    private var isWindowVisible: Bool {
        self.window?.occlusionState.contains(.visible) == true
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        self.wantsLayer = true
        for bar in self.layers {
            bar.anchorPoint = CGPoint(x: 0.5, y: 1)
            bar.cornerRadius = 1.5
            self.layer?.addSublayer(bar)
        }
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isFlipped: Bool {
        true
    }

    override var wantsUpdateLayer: Bool {
        true
    }

    override func hitTest(_: NSPoint) -> NSView? {
        nil
    }

    override func updateLayer() {
        self.effectiveAppearance.performAsCurrentDrawingAppearance {
            let color = self.color.cgColor
            self.layers.forEach { $0.backgroundColor = color }
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        self.needsDisplay = true
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let occlusionObserver {
            NotificationCenter.default.removeObserver(occlusionObserver)
        }
        self.occlusionObserver = nil
        if let window {
            self.occlusionObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: nil
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.windowOcclusionDidChange() }
            }
        }
        self.windowOcclusionDidChange()
    }

    private func windowOcclusionDidChange() {
        self.laidOut = nil
        self.needsLayout = true
        self.layout()
    }

    override func layout() {
        super.layout()
        let state = LayoutState(size: self.bounds.size, reduceMotion: self.reduceMotion, isWindowVisible: self.isWindowVisible)
        guard state != self.laidOut else { return }
        self.laidOut = state
        let height = self.bounds.height
        let originX = (self.bounds.width - Self.contentWidth) / 2
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (index, (layer, bar)) in zip(self.layers, Self.bars).enumerated() {
            layer.removeAllAnimations()
            layer.bounds.size = CGSize(width: Self.barWidth, height: height * (self.reduceMotion ? 0.5 : 0.3))
            layer.position = CGPoint(x: originX + CGFloat(index) * (Self.barWidth + Self.spacing) + Self.barWidth / 2, y: height)
            guard !state.reduceMotion, state.isWindowVisible else { continue }
            let animation = CABasicAnimation(keyPath: "bounds.size.height")
            animation.fromValue = height * 0.3
            animation.toValue = height * bar.peak
            animation.duration = bar.duration
            animation.autoreverses = true
            animation.repeatCount = .infinity
            animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            animation.beginTime = layer.convertTime(CACurrentMediaTime(), from: nil) + Double(index) * 0.15
            animation.fillMode = .backwards
            layer.add(animation, forKey: "equalizer")
        }
        CATransaction.commit()
    }
}
