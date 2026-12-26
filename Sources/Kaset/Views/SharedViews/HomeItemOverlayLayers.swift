import AppKit

@MainActor
final class HomeItemOverlayLayers {
    enum Like {
        case hidden
        case shown(liked: Bool)
    }

    let text = CALayer()
    let like = CALayer()
    let rank = CALayer()
    private var textKey: String?

    init() {
        self.text.contentsGravity = .resize
        self.like.contentsGravity = .center
        self.like.isHidden = true
        self.rank.isHidden = true
    }

    func layout(card: HomeItemCard, likeFrame: NSRect) {
        self.text.frame = NSRect(x: 0, y: card.artworkHeight, width: card.width, height: card.scale.scaled(HomeItemCell.height) - card.artworkHeight)
        self.like.frame = likeFrame
        self.rank.frame = NSRect(x: card.isRightToLeft ? 0 : 8, y: 0, width: card.width - 8, height: card.artworkHeight)
        self.rank.contentsGravity = card.isRightToLeft ? .topRight : .topLeft
    }

    func updateText(_ card: HomeItemCard?, appearance: NSAppearance, scale: CGFloat) {
        guard let card else {
            self.setText(nil, key: nil, scale: scale)
            return
        }
        let key = "\(card.text.key)-\(appearance.name.rawValue)-\(scale)"
        guard key != self.textKey else { return }
        let image = HomeItemCardArt.textImage(card.text, appearance: appearance, scale: scale)
        self.setText(image, key: image == nil ? nil : key, scale: scale)
    }

    func fadeNextText() {
        let fade = CATransition()
        fade.type = .fade
        fade.duration = 0.35
        self.text.add(fade, forKey: "recolor")
    }

    func clearText() {
        self.setText(nil, key: nil, scale: self.text.contentsScale)
    }

    private func setText(_ image: CGImage?, key: String?, scale: CGFloat) {
        HomeItemCardArt.withoutActions {
            self.text.contents = image
            self.text.contentsScale = scale
        }
        self.textKey = key
    }

    func update(card: HomeItemCard?, like: Like, appearance: NSAppearance, scale: CGFloat) {
        HomeItemCardArt.withoutActions {
            if case let .shown(liked) = like {
                self.like.isHidden = false
                self.like.contents = HomeItemCardArt.likeImage(liked: liked, appearance: appearance, scale: scale)
            } else {
                self.like.isHidden = true
                self.like.contents = nil
            }
            self.rank.isHidden = card?.rank == nil
            appearance.performAsCurrentDrawingAppearance {
                self.rank.contents = card.flatMap { card in
                    card.rank.flatMap { HomeItemCardArt.rankImage($0, isRightToLeft: card.isRightToLeft, windowScale: card.scale, scale: scale) }
                }
            }
            self.like.contentsScale = scale
            self.rank.contentsScale = scale
        }
    }
}
