import AppKit
import SwiftUI

extension EnvironmentValues {
    @Entry var usesProgressiveBlur = false
}

struct ProgressiveBlur: NSViewRepresentable {
    enum Availability {
        case available
        case reducedTransparency
        case unsupported

        @MainActor static func current(reduceTransparency: Bool) -> Availability {
            guard ProgressiveBlur.isSupported else { return .unsupported }
            return reduceTransparency ? .reducedTransparency : .available
        }
    }

    static let sidebarReach: CGFloat = 400
    static let maximumRadius: CGFloat = 6

    let edge: VerticalEdge
    var strength: CGFloat = 1

    static let isSupported: Bool = {
        #if DEBUG
            guard ProcessInfo.processInfo.environment["KASET_DEBUG_DISABLE_EDGE_BLUR"] != "1" else { return false }
        #endif
        return ProgressiveBlurView.makeFilter(edge: .top, radius: 1) != nil && ProgressiveBlurView.backdropType != nil
    }()

    func makeNSView(context _: Context) -> ProgressiveBlurView {
        ProgressiveBlurView(edge: self.edge, radius: self.strength * Self.maximumRadius)
    }

    func updateNSView(_ view: ProgressiveBlurView, context _: Context) {
        view.radius = self.strength * Self.maximumRadius
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView _: ProgressiveBlurView, context _: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions()
    }
}

enum EdgeFalloff {
    static func blur(at distance: Double) -> Double {
        let falloff = Self.background(at: distance)
        return pow(falloff, 1.35)
    }

    static func background(at distance: Double) -> Double {
        let value = min(max(1 - distance, 0), 1)
        return value * value * value * (value * (value * 6 - 15) + 10)
    }

    static func gradient(_ color: Color) -> Gradient {
        let stops = Self.stops { color.opacity($0) }
        return Gradient(stops: stops)
    }

    static func contentMask(strength: Double) -> Gradient {
        let stops = Self.stops { Color.black.opacity(1 - $0 * strength) }
        return Gradient(stops: stops)
    }

    private static func stops(_ color: (Double) -> Color) -> [Gradient.Stop] {
        (0 ... 24).map { step in
            let distance = Double(step) / 24
            return Gradient.Stop(color: color(Self.background(at: distance)), location: distance)
        }
    }
}

final class ProgressiveBlurView: NSView {
    static let backdropType = NSClassFromString("CABackdropLayer") as? CALayer.Type

    private static let filterName = "progressiveBlur"
    private static let maskHeight = 256
    private let backdrop: CALayer

    var radius: CGFloat {
        didSet {
            guard self.radius != oldValue, self.backdrop.filters?.isEmpty == false else { return }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            self.backdrop.setValue(self.radius, forKeyPath: "filters.\(Self.filterName).inputRadius")
            CATransaction.commit()
        }
    }

    init(edge: VerticalEdge, radius: CGFloat) {
        self.radius = radius
        self.backdrop = Self.backdropType?.init() ?? CALayer()
        super.init(frame: .zero)
        self.wantsLayer = true
        self.backdrop.filters = Self.makeFilter(edge: edge, radius: radius).map { [$0] }
        self.layer?.addSublayer(self.backdrop)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        nil
    }

    override func hitTest(_: NSPoint) -> NSView? {
        nil
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        self.backdrop.frame = self.bounds
        self.backdrop.setValue(self.window?.backingScaleFactor ?? 2, forKey: "scale")
        CATransaction.commit()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        self.needsLayout = true
    }

    static func makeFilter(edge: VerticalEdge, radius: CGFloat) -> NSObject? {
        let factory = NSSelectorFromString("filterWithType:")
        guard let type = NSClassFromString("CAFilter") as? NSObject.Type, type.responds(to: factory),
              let filter = type.perform(factory, with: "variableBlur")?.takeUnretainedValue() as? NSObject,
              filter.responds(to: NSSelectorFromString("inputKeys")),
              let keys = filter.value(forKey: "inputKeys") as? [String],
              Set(["inputRadius", "inputMaskImage", "inputNormalizeEdges"]).isSubset(of: keys),
              let mask = Self.mask(edge: edge)
        else { return nil }
        filter.setValue(Self.filterName, forKey: "name")
        filter.setValue(radius, forKey: "inputRadius")
        filter.setValue(mask, forKey: "inputMaskImage")
        filter.setValue(true, forKey: "inputNormalizeEdges")
        return filter
    }

    private static func mask(edge: VerticalEdge) -> CGImage? {
        let height = Self.maskHeight
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                  data: nil, width: 1, height: height, bitsPerComponent: 8, bytesPerRow: 4,
                  space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              )
        else { return nil }
        for row in 0 ..< height {
            let fromBottom = (Double(row) + 0.5) / Double(height)
            let alpha = EdgeFalloff.blur(at: edge == .bottom ? fromBottom : 1 - fromBottom)
            context.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: alpha))
            context.fill(CGRect(x: 0, y: row, width: 1, height: 1))
        }
        return context.makeImage()
    }
}
