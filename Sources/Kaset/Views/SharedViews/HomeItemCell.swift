import AppKit
import SwiftUI

@MainActor
final class HomeItemCell: NSView {
    nonisolated static let artworkHeight: CGFloat = 160
    nonisolated static let height: CGFloat = 220
    static let cornerRadius: CGFloat = 8
    static let likeButtonSize: CGFloat = 22
    static let activationKeyCodes: Set<UInt16> = [36, 76, 49]

    static func isPlainSpace(_ event: NSEvent, firstResponder: Bool) -> Bool {
        firstResponder && event.keyCode == 49 && event.modifierFlags.isDisjoint(with: [.command, .control, .option, .shift])
    }

    var menuProvider: (() -> NSMenu?)?
    var activateAction: (() -> Void)?
    private let artwork = HomeItemArtworkLayers()
    private let overlays = HomeItemOverlayLayers()
    private var playOverlay: NSHostingView<AnyView>?
    private(set) var card: HomeItemCard?
    private var isLiked = false
    private var isLikeFocused = false
    private(set) var isHovered = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        self.wantsLayer = true
        self.layerContentsRedrawPolicy = .onSetNeedsDisplay
        for layer in [self.overlays.text, self.artwork.liftLayer, self.overlays.rank, self.overlays.like] {
            self.layer?.addSublayer(layer)
        }
        self.focusRingType = .exterior
        self.setAccessibilityElement(true)
        self.setAccessibilityRole(.button)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        nil
    }

    override var isFlipped: Bool {
        true
    }

    override var wantsUpdateLayer: Bool {
        true
    }

    private var scale: CGFloat {
        self.window?.backingScaleFactor ?? 2
    }

    private var width: CGFloat {
        self.card?.width ?? 0
    }

    var likeButtonFrame: NSRect? {
        guard let card, card.supportsLike, self.isLiked || self.isHovered || self.isLikeFocused else { return nil }
        return self.likeControlFrame
    }

    private var likeControlFrame: NSRect {
        let x = self.card?.isRightToLeft == true ? 6 : self.width - 6 - Self.likeButtonSize
        return NSRect(x: x, y: 6, width: Self.likeButtonSize, height: Self.likeButtonSize)
    }

    func configure(_ card: HomeItemCard) {
        let previous = self.card
        self.card = card
        if previous?.isRightToLeft != card.isRightToLeft || previous?.scale != card.scale {
            self.needsLayout = true
            self.needsDisplay = true
            self.noteFocusRingMaskChanged()
        }
        guard let previous, previous.hasSameContent(as: card) else {
            self.reload(sameItem: previous?.item.id == card.item.id)
            return
        }
        if previous.scale != card.scale {
            self.artwork.load(card, animated: false)
        }
        if previous.caption != card.caption || previous.heading != card.heading {
            self.overlays.fadeNextText()
            self.needsDisplay = true
        }
        self.updateOverlays()
        if self.isHovered {
            self.updatePlayOverlay()
        }
    }

    private func reload(sameItem: Bool) {
        guard let card else { return }
        self.setLikeFocused(self.isLikeFocused)
        HomeItemCardArt.withoutActions { self.artwork.configure(item: card.item) }
        if !sameItem {
            self.isLiked = false
            self.setHovered(false, animated: false)
        } else if self.isHovered {
            self.updatePlayOverlay()
        }
        self.artwork.load(card, animated: !card.environment.accessibilityReduceMotion)
        self.updateOverlays()
        self.needsLayout = true
        self.needsDisplay = true
        self.updateAccessibility()
    }

    override func layout() {
        super.layout()
        guard let card else { return }
        HomeItemCardArt.withoutActions {
            self.artwork.layout(in: NSRect(origin: .zero, size: card.artworkSize), scale: self.scale)
            self.overlays.layout(card: card, likeFrame: self.likeControlFrame)
        }
        self.updateOverlays()
    }

    override func updateLayer() {
        self.overlays.updateText(self.card, appearance: self.effectiveAppearance, scale: self.scale)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if self.window == nil {
            self.overlays.clearText()
        } else {
            self.needsDisplay = true
        }
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        self.needsLayout = true
        self.needsDisplay = true
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        self.needsDisplay = true
        if let card {
            HomeItemCardArt.withoutActions { self.artwork.refreshBackdrop(for: card.item) }
        }
        self.updateOverlays()
    }

    private func updateOverlays() {
        let like: HomeItemOverlayLayers.Like = self.likeButtonFrame == nil ? .hidden : .shown(liked: self.isLiked)
        self.overlays.update(card: self.card, like: like, appearance: self.effectiveAppearance, scale: self.scale)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        self.menuProvider?() ?? super.menu(for: event)
    }

    func setLiked(_ liked: Bool) {
        guard liked != self.isLiked else { return }
        self.isLiked = liked
        self.updateOverlays()
        self.updateAccessibility()
    }

    func toggleLike() {
        guard let card, card.supportsLike, case let .song(song) = card.item else { return }
        HapticService.success()
        if self.isLiked {
            SongActionsHelper.unlikeSong(song, likeStatusManager: .shared)
        } else {
            SongActionsHelper.likeSong(song, likeStatusManager: .shared)
        }
    }

    func setHovered(_ hovered: Bool, animated: Bool) {
        guard hovered != self.isHovered || !animated else { return }
        self.isHovered = hovered
        self.artwork.setLifted(hovered, animated: animated)
        self.updatePlayOverlay()
        self.updateOverlays()
    }

    private func updatePlayOverlay() {
        guard let card, case .song = card.item, self.isHovered else {
            self.playOverlay?.removeFromSuperview()
            self.playOverlay = nil
            return
        }
        let root = AnyView(SongCoverPlayOverlay(size: CGSize(width: 48, height: 48)).environment(\.self, card.environment))
        let overlay = self.playOverlay ?? NSHostingView(rootView: root)
        overlay.rootView = root
        overlay.sizingOptions = []
        overlay.frame = NSRect(x: self.width / 2 - 24, y: card.artworkHeight / 2 - 24, width: 48, height: 48)
        if overlay.superview == nil {
            self.addSubview(overlay)
        }
        self.playOverlay = overlay
    }

    private func updateAccessibility() {
        guard let card else { return }
        self.setAccessibilityLabel(card.accessibilityLabel)
        self.setAccessibilityCustomActions(card.accessibilityActions(isLiked: self.isLiked) { [weak self] in self?.toggleLike() })
    }

    override func accessibilityPerformPress() -> Bool {
        guard let activateAction else { return false }
        activateAction()
        return true
    }

    override var acceptsFirstResponder: Bool {
        NSApp.isFullKeyboardAccessEnabled
    }

    override func becomeFirstResponder() -> Bool {
        guard super.becomeFirstResponder() else { return false }
        self.setLikeFocused(self.window?.keyViewSelectionDirection == .selectingPrevious)
        self.scrollToVisible(self.bounds)
        return true
    }

    override func resignFirstResponder() -> Bool {
        guard super.resignFirstResponder() else { return false }
        self.setLikeFocused(false)
        return true
    }

    override var focusRingMaskBounds: NSRect {
        if self.isLikeFocused, let likeButtonFrame {
            return likeButtonFrame
        }
        return NSRect(origin: .zero, size: self.card?.artworkSize ?? .zero)
    }

    override func drawFocusRingMask() {
        NSBezierPath(roundedRect: self.focusRingMaskBounds, xRadius: Self.cornerRadius, yRadius: Self.cornerRadius).fill()
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard Self.isPlainSpace(event, firstResponder: self.window?.firstResponder === self) else {
            return super.performKeyEquivalent(with: event)
        }
        self.keyDown(with: event)
        return true
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 48, event.modifierFlags.isDisjoint(with: [.command, .control, .option]) {
            self.moveKeyboardFocus(backwards: event.modifierFlags.contains(.shift))
        } else if Self.activationKeyCodes.contains(event.keyCode) {
            if self.isLikeFocused {
                self.toggleLike()
            } else {
                self.activateAction?()
            }
        } else {
            super.keyDown(with: event)
        }
    }

    private func moveKeyboardFocus(backwards: Bool) {
        switch (backwards, self.isLikeFocused) {
        case (true, true):
            self.setLikeFocused(false)
        case (true, false):
            self.window?.selectPreviousKeyView(self)
            if self.window?.firstResponder === self {
                self.setLikeFocused(true)
            }
        case (false, false) where self.card?.supportsLike == true:
            self.setLikeFocused(true)
        case (false, _):
            self.setLikeFocused(false)
            self.window?.selectNextKeyView(self)
        }
    }

    private func setLikeFocused(_ focused: Bool) {
        let focused = focused && self.card?.supportsLike == true
        guard focused != self.isLikeFocused else { return }
        self.isLikeFocused = focused
        self.updateOverlays()
        self.noteFocusRingMaskChanged()
    }
}
