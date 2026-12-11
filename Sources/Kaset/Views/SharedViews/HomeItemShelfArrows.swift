import AppKit

@MainActor
final class HomeItemShelfArrowView: NSView {
    enum Side {
        case left
        case right
    }

    private enum Material {
        case glass
        case legacy
    }

    static let size: CGFloat = 38

    weak var shelf: HomeItemShelfView?
    private(set) var isVisible = false
    private(set) var isFocused = false
    private let side: Side
    private let chevron = NSImageView()
    private var background: NSView?
    private var shelfLabel = ""
    private var material: Material?
    private var isShelfProminent = false
    private var isPressed = false

    init(side: Side) {
        self.side = side
        super.init(frame: .zero)
        self.wantsLayer = true
        self.isHidden = true
        self.alphaValue = 0
        self.focusRingType = .exterior
        self.layer?.shadowColor = NSColor.black.cgColor
        self.applyShadow()
        self.chevron.image = NSImage(systemSymbolName: side == .left ? "chevron.left" : "chevron.right", accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 16, weight: .semibold))
        self.chevron.contentTintColor = .labelColor
        self.chevron.imageScaling = .scaleNone
        self.setAccessibilityElement(true)
        self.setAccessibilityRole(.button)
        self.setAccessibilityHelp(CarouselShelfPagingControls.accessibilityHint)
        self.setAccessibilityChildren([])
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        nil
    }

    func configure(shelfLabel: String, usesLegacyMaterial: Bool) {
        if shelfLabel != self.shelfLabel {
            self.shelfLabel = shelfLabel
            self.setAccessibilityLabel(CarouselShelfPagingControls.accessibilityLabel(shelf: shelfLabel, isLeft: self.side == .left))
        }
        let material = usesLegacyMaterial ? Material.legacy : .glass
        guard material != self.material else { return }
        self.material = material
        self.background?.removeFromSuperview()
        let background = Self.makeBackground(material, chevron: self.chevron)
        background.frame = self.bounds
        background.autoresizingMask = [.width, .height]
        self.chevron.frame = background.bounds
        self.chevron.autoresizingMask = [.width, .height]
        self.addSubview(background)
        self.background = background
    }

    private static func makeBackground(_ material: Material, chevron: NSView) -> NSView {
        if material == .glass, #available(macOS 26.0, *) {
            let glass = NSGlassEffectView()
            glass.cornerRadius = Self.size / 2
            glass.contentView = chevron
            return glass
        }
        let view = NSVisualEffectView()
        view.material = .popover
        view.blendingMode = .withinWindow
        view.state = .active
        view.wantsLayer = true
        view.layer?.cornerRadius = Self.size / 2
        view.layer?.masksToBounds = true
        view.addSubview(chevron)
        return view
    }

    func setVisible(_ visible: Bool, animated: Bool) {
        guard visible != self.isVisible else { return }
        self.isVisible = visible
        self.isHidden = self.isHidden && !visible
        guard animated else {
            self.applyShadow()
            self.alphaValue = self.targetAlpha
            self.setScale(1)
            self.isHidden = !visible
            return
        }
        if visible {
            self.setScale(0.9)
        }
        self.animate(scale: visible ? self.restingScale : 0.9) { [weak self] in
            guard let self, !self.isVisible else { return }
            self.isHidden = true
        }
    }

    func setShelfProminent(_ prominent: Bool) {
        guard prominent != self.isShelfProminent else { return }
        self.isShelfProminent = prominent
        if self.isVisible {
            self.animate(scale: self.restingScale)
        }
    }

    private var targetAlpha: CGFloat {
        guard self.isVisible else { return 0 }
        return self.isShelfProminent || self.isFocused ? 1 : 0.72
    }

    private var restingScale: CGFloat {
        self.isFocused ? 1.04 : 1
    }

    private func animate(scale: CGFloat, completion: (@MainActor () -> Void)? = nil) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.15
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            context.allowsImplicitAnimation = true
            self.animator().alphaValue = self.targetAlpha
            self.applyShadow()
            self.setScale(scale)
        } completionHandler: {
            MainActor.assumeIsolated { completion?() }
        }
    }

    private func applyShadow() {
        let prominent = self.isShelfProminent || self.isFocused
        self.layer?.shadowOpacity = prominent ? 0.18 : 0.10
        self.layer?.shadowRadius = prominent ? 10 : 8
        self.layer?.shadowOffset = CGSize(width: 0, height: prominent ? -4 : -3)
    }

    private func setScale(_ scale: CGFloat) {
        let center = CGPoint(x: self.bounds.midX, y: self.bounds.midY)
        var transform = CATransform3DMakeTranslation(center.x, center.y, 0)
        transform = CATransform3DScale(transform, scale, scale, 1)
        self.layer?.transform = CATransform3DTranslate(transform, -center.x, -center.y, 0)
    }

    override func layout() {
        super.layout()
        self.layer?.shadowPath = CGPath(ellipseIn: self.bounds, transform: nil)
        self.layer?.cornerRadius = self.bounds.width / 2
        self.setScale(self.isVisible ? self.restingScale : 0.9)
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        self.isVisible && self.circleContains(self.convert(point, from: self.superview)) ? self : nil
    }

    private func circleContains(_ point: NSPoint) -> Bool {
        hypot(point.x - self.bounds.midX, point.y - self.bounds.midY) <= self.bounds.width / 2
    }

    override func mouseDown(with _: NSEvent) {
        self.isPressed = true
        self.background?.alphaValue = 0.75
    }

    override func mouseDragged(with event: NSEvent) {
        self.background?.alphaValue = self.circleContains(self.convert(event.locationInWindow, from: nil)) ? 0.75 : 1
    }

    override func mouseUp(with event: NSEvent) {
        defer {
            self.isPressed = false
            self.background?.alphaValue = 1
        }
        if self.isPressed, self.circleContains(self.convert(event.locationInWindow, from: nil)) {
            self.shelf?.page(fromArrowAt: self.side)
        }
    }

    override func accessibilityPerformPress() -> Bool {
        guard self.isVisible else { return false }
        self.shelf?.page(fromArrowAt: self.side)
        return true
    }

    override var acceptsFirstResponder: Bool {
        NSApp.isFullKeyboardAccessEnabled && self.isVisible && NSApp.currentEvent?.type != .leftMouseDown
    }

    override func becomeFirstResponder() -> Bool {
        guard super.becomeFirstResponder() else { return false }
        self.setFocused(true)
        self.scrollToVisible(self.bounds)
        return true
    }

    override func resignFirstResponder() -> Bool {
        guard super.resignFirstResponder() else { return false }
        self.setFocused(false)
        return true
    }

    private func setFocused(_ focused: Bool) {
        self.isFocused = focused
        if self.isVisible {
            self.animate(scale: self.restingScale)
        }
        self.shelf?.updateArrowProminence()
    }

    override var focusRingMaskBounds: NSRect {
        self.bounds
    }

    override func drawFocusRingMask() {
        NSBezierPath(ovalIn: self.bounds).fill()
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard HomeItemCell.isPlainSpace(event, firstResponder: self.window?.firstResponder === self) else {
            return super.performKeyEquivalent(with: event)
        }
        self.shelf?.page(fromArrowAt: self.side)
        return true
    }

    override func keyDown(with event: NSEvent) {
        if HomeItemCell.activationKeyCodes.contains(event.keyCode) {
            self.shelf?.page(fromArrowAt: self.side)
        } else {
            super.keyDown(with: event)
        }
    }
}
