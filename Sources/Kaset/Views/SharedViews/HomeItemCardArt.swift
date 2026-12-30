import AppKit
import SwiftUI

struct SongCoverPlayOverlay: View {
    let size: CGSize

    var body: some View {
        Image(systemName: "play.fill")
            .windowFont(.title2)
            .foregroundStyle(.primary)
            .offset(x: 2)
            .frame(width: self.size.width, height: self.size.height)
            .compatGlass(interactive: false, in: .circle)
            .allowsHitTesting(false)
    }
}

@MainActor
enum HomeItemCardArt {
    struct Text: Hashable {
        let title: String
        let subtitle: String
        let isExplicit: Bool
        let width: CGFloat
        let windowScale: MainWindowScale
        let isRightToLeft: Bool
        var heading: NSColor?
        var caption: NSColor?

        var height: CGFloat {
            self.windowScale.scaled(HomeItemCell.height - HomeItemCell.artworkHeight)
        }

        var key: String {
            [self.title, self.subtitle, "\(self.isExplicit)", "\(self.width)", "\(self.windowScale.rawValue)", "\(self.isRightToLeft)", self.heading?.description ?? "", self.caption?.description ?? ""].joined(separator: "\u{1F}")
        }
    }

    private static var symbols: [String: CGImage] = [:]
    private static let textImages: NSCache<NSString, CGImage> = {
        let cache = NSCache<NSString, CGImage>()
        cache.totalCostLimit = 24 * 1024 * 1024
        return cache
    }()

    static func mayContainColorGlyphs(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            scalar.value == 0xFE0F || scalar.properties.isEmojiPresentation || (scalar.value >= 0x1F000 && scalar.properties.isEmoji)
        }
    }

    static func textImage(_ text: Text, appearance: NSAppearance, scale: CGFloat) -> CGImage? {
        let key = "\(text.key)\u{1F}\(appearance.name.rawValue)\u{1F}\(scale)" as NSString
        if let cached = self.textImages.object(forKey: key) {
            return cached
        }
        var image: CGImage?
        appearance.performAsCurrentDrawingAppearance {
            let size = NSSize(width: text.width, height: text.height)
            let grayscale = text.caption == nil && !Self.mayContainColorGlyphs(text.title + text.subtitle)
            image = self.render(size: size, scale: scale, flipped: true, grayscale: grayscale) { _ in self.draw(text) }
        }
        if let image {
            self.textImages.setObject(image, forKey: key, cost: image.bytesPerRow * image.height)
        }
        return image
    }

    static func withoutActions(_ body: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        body()
        CATransaction.commit()
    }

    static func likeImage(liked: Bool, appearance: NSAppearance, scale: CGFloat) -> CGImage? {
        let color: NSColor = liked ? .systemRed : .secondaryLabelColor
        return self.symbol(liked ? "hand.thumbsup.fill" : "hand.thumbsup", style: Self.symbolStyle(pointSize: 13, color: color), canvas: HomeItemCell.likeButtonSize, appearance: appearance, scale: scale)
    }

    static func placeholderIcon(_ name: String, scale: CGFloat) -> CGImage? {
        self.symbol(name, style: self.symbolStyle(pointSize: 36, color: NSColor.white.withAlphaComponent(0.8)), canvas: nil, appearance: NSAppearance(named: .aqua), scale: scale)
    }

    static func rankImage(_ rank: Int, isRightToLeft: Bool, windowScale: MainWindowScale, scale: CGFloat) -> CGImage? {
        let base = NSFont.systemFont(ofSize: windowScale.scaled(32), weight: .bold)
        let rankFont = base.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: base.pointSize) } ?? base
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.windowBackgroundColor.withAlphaComponent(0.8)
        shadow.shadowBlurRadius = 4
        shadow.shadowOffset = NSSize(width: 0, height: -1)
        let string = NSAttributedString(string: "\(rank)", attributes: [.font: rankFont, .foregroundColor: NSColor.labelColor, .shadow: shadow])
        let size = string.size()
        return self.render(size: NSSize(width: ceil(size.width) + 8, height: ceil(size.height) + 8), scale: scale) { _ in
            string.draw(at: NSPoint(x: isRightToLeft ? 8 : 0, y: 4))
        }
    }

    private static func symbolStyle(pointSize: CGFloat, color: NSColor) -> NSImage.SymbolConfiguration {
        NSImage.SymbolConfiguration(pointSize: pointSize, weight: .regular).applying(.init(paletteColors: [color]))
    }

    private static func symbol(_ name: String, style: NSImage.SymbolConfiguration, canvas: CGFloat?, appearance: NSAppearance?, scale: CGFloat) -> CGImage? {
        let key = "\(name)-\(canvas ?? 0)-\(appearance?.name.rawValue ?? "")-\(scale)"
        if let cached = self.symbols[key] {
            return cached
        }
        guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(style) else { return nil }
        var rendered: CGImage?
        (appearance ?? NSAppearance.currentDrawing()).performAsCurrentDrawingAppearance {
            let size = canvas.map { NSSize(width: $0, height: $0) } ?? image.size
            rendered = self.render(size: size, scale: scale) { rect in
                image.draw(in: NSRect(x: rect.midX - image.size.width / 2, y: rect.midY - image.size.height / 2, width: image.size.width, height: image.size.height))
            }
        }
        self.symbols[key] = rendered
        return rendered
    }

    private static func draw(_ text: Text) {
        let scale = text.windowScale
        let titleFont = NSFont.systemFont(ofSize: scale.scaled(13), weight: .medium)
        let subtitleFont = NSFont.systemFont(ofSize: scale.scaled(11))
        let top = scale.scaled(8).rounded()
        let badgeSize = scale.scaled(12)
        let titleWidth = text.width - (text.isExplicit ? badgeSize + 6 : 0)
        let alignment: NSTextAlignment = text.isRightToLeft ? .right : .left
        let title = NSAttributedString(string: text.title, attributes: [
            .font: titleFont, .foregroundColor: text.heading ?? .labelColor, .paragraphStyle: Self.paragraph(.byWordWrapping, alignment),
        ])
        let lineHeight = ceil(titleFont.ascender) - floor(titleFont.descender) + ceil(titleFont.leading)
        let options: NSString.DrawingOptions = [.usesLineFragmentOrigin, .truncatesLastVisibleLine]
        let bounds = title.boundingRect(with: NSSize(width: titleWidth, height: lineHeight * 2), options: options)
        let titleRect = NSRect(x: text.isRightToLeft ? text.width - titleWidth : 0, y: top, width: titleWidth, height: min(ceil(bounds.height), lineHeight * 2))
        title.draw(with: titleRect, options: options)
        if text.isExplicit {
            let used = min(ceil(bounds.width), titleWidth)
            let x = text.isRightToLeft ? text.width - used - 6 - badgeSize : used + 6
            Self.drawBadge(in: NSRect(x: x, y: top + (lineHeight - badgeSize) / 2, width: badgeSize, height: badgeSize), color: text.caption ?? .secondaryLabelColor)
        }
        guard !text.subtitle.isEmpty else { return }
        let subtitle = NSAttributedString(string: text.subtitle, attributes: [
            .font: subtitleFont, .foregroundColor: text.caption ?? .secondaryLabelColor, .paragraphStyle: Self.paragraph(.byTruncatingTail, alignment),
        ])
        let height = ceil(subtitleFont.ascender - subtitleFont.descender) + 2
        subtitle.draw(with: NSRect(x: 0, y: titleRect.maxY + scale.scaled(4).rounded(), width: text.width, height: height), options: [.usesLineFragmentOrigin])
    }

    private static func drawBadge(in rect: NSRect, color: NSColor) {
        color.setFill()
        NSBezierPath(roundedRect: rect, xRadius: 2.5, yRadius: 2.5).fill()
        let letter = NSAttributedString(string: String(localized: "E"), attributes: [.font: NSFont.systemFont(ofSize: rect.height * 2 / 3, weight: .semibold), .foregroundColor: NSColor.windowBackgroundColor])
        let size = letter.size()
        letter.draw(at: NSPoint(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2))
    }

    private static func paragraph(_ lineBreakMode: NSLineBreakMode, _ alignment: NSTextAlignment) -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = lineBreakMode
        style.alignment = alignment
        return style
    }

    static func render(size: NSSize, scale: CGFloat, flipped: Bool = false, grayscale: Bool = false, draw: (NSRect) -> Void) -> CGImage? {
        let bounds = NSRect(x: 0, y: 0, width: ceil(size.width), height: ceil(size.height))
        guard let space = CGColorSpace(name: grayscale ? CGColorSpace.genericGrayGamma2_2 : CGColorSpace.sRGB),
              let context = CGContext(
                  data: nil, width: Int(bounds.width * scale), height: Int(bounds.height * scale), bitsPerComponent: 8,
                  bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              )
        else { return nil }
        context.scaleBy(x: scale, y: scale)
        if flipped {
            context.translateBy(x: 0, y: bounds.height)
            context.scaleBy(x: 1, y: -1)
        }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: flipped)
        defer { NSGraphicsContext.restoreGraphicsState() }
        draw(bounds)
        return context.makeImage()
    }
}

@MainActor
final class HomeItemArtworkLayers {
    let liftLayer = CALayer()
    private let contentLayer = CALayer()
    private let gradientLayer = CAGradientLayer()
    private let iconLayer = CALayer()
    private let imageLayer = CALayer()
    private var symbol = ""
    private var loadTask: Task<Void, Never>?

    init() {
        self.liftLayer.shadowColor = NSColor.black.cgColor
        self.liftLayer.shadowRadius = 12
        self.liftLayer.shadowOffset = CGSize(width: 0, height: 4)
        self.liftLayer.shadowOpacity = 0
        self.contentLayer.cornerRadius = HomeItemCell.cornerRadius
        self.contentLayer.masksToBounds = true
        self.gradientLayer.startPoint = .zero
        self.gradientLayer.endPoint = CGPoint(x: 1, y: 1)
        self.iconLayer.contentsGravity = .center
        self.iconLayer.contentsScale = 2
        for layer in [self.gradientLayer, self.iconLayer, self.imageLayer] {
            self.contentLayer.addSublayer(layer)
        }
        self.liftLayer.addSublayer(self.contentLayer)
    }

    func layout(in frame: CGRect, scale: CGFloat) {
        let bounds = CGRect(origin: .zero, size: frame.size)
        self.liftLayer.bounds = bounds
        self.liftLayer.position = CGPoint(x: frame.midX, y: frame.midY)
        for layer in [self.contentLayer, self.gradientLayer, self.imageLayer, self.iconLayer] {
            layer.frame = bounds
        }
        self.imageLayer.contentsScale = scale
        if self.iconLayer.contentsScale != scale {
            self.iconLayer.contentsScale = scale
            self.iconLayer.contents = HomeItemCardArt.placeholderIcon(self.symbol, scale: scale)
        }
        let radius = HomeItemCell.cornerRadius
        self.liftLayer.shadowPath = CGPath(roundedRect: bounds, cornerWidth: radius, cornerHeight: radius, transform: nil)
    }

    func configure(item: HomeSectionItem) {
        self.imageLayer.contents = nil
        self.imageLayer.isHidden = true
        self.gradientLayer.isHidden = false
        self.imageLayer.contentsGravity = item.isVideoSong ? .resizeAspect : .resizeAspectFill
        self.refreshBackdrop(for: item)
        self.symbol = Self.placeholderSymbol(for: item)
        self.iconLayer.contents = HomeItemCardArt.placeholderIcon(self.symbol, scale: self.iconLayer.contentsScale)
        self.iconLayer.isHidden = false
    }

    func refreshBackdrop(for item: HomeSectionItem) {
        let colors = item.isVideoSong ? Array(repeating: NSColor.controlBackgroundColor.withAlphaComponent(0.55), count: 2) : Self.placeholderColors(for: item)
        self.gradientLayer.colors = colors.map(\.cgColor)
    }

    func load(_ card: HomeItemCard, animated: Bool) {
        self.loadTask?.cancel()
        let urls = Self.thumbnailURLs(for: card.item)
        let targetSize = card.artworkSize
        if let url = urls.first, let cached = ImageCache.shared.cachedImage(for: url, targetSize: targetSize) {
            HomeItemCardArt.withoutActions { self.setImage(cached, animated: false) }
            return
        }
        self.loadTask = Task { [weak self] in
            for url in urls {
                let image = await ImageCache.shared.image(for: url, targetSize: targetSize)
                guard !Task.isCancelled else { return }
                if let image {
                    HomeItemCardArt.withoutActions { self?.setImage(image, animated: animated) }
                    return
                }
            }
        }
    }

    static func thumbnailURLs(for item: HomeSectionItem) -> [URL] {
        let candidates: [URL?] = if item.isVideoSong, case let .song(song) = item {
            [song.wideHighQualityThumbnailURL, item.thumbnailURL?.highQualityThumbnailURL, song.fallbackThumbnailURL]
        } else {
            [item.thumbnailURL?.highQualityThumbnailURL]
        }
        var seen = Set<URL>()
        return candidates.compactMap(\.self).filter { seen.insert($0).inserted }
    }

    private func setImage(_ image: NSImage, animated: Bool) {
        self.imageLayer.contents = image.cgImage(forProposedRect: nil, context: nil, hints: nil)
        self.imageLayer.isHidden = false
        self.iconLayer.isHidden = true
        self.gradientLayer.isHidden = self.imageLayer.contentsGravity != .resizeAspect
        guard animated else { return }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0
        fade.toValue = 1
        fade.duration = 0.25
        self.imageLayer.add(fade, forKey: "fadeIn")
    }

    func setLifted(_ lifted: Bool, animated: Bool) {
        CATransaction.begin()
        if animated {
            CATransaction.setAnimationDuration(0.25)
            CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeOut))
        } else {
            CATransaction.setDisableActions(true)
        }
        self.liftLayer.transform = lifted ? CATransform3DMakeScale(1.02, 1.02, 1) : CATransform3DIdentity
        self.liftLayer.shadowOpacity = lifted ? 0.15 : 0
        CATransaction.commit()
    }

    private static func placeholderSymbol(for item: HomeSectionItem) -> String {
        switch item {
        case .song: item.isVideoSong ? "play.rectangle" : "music.note"
        case .album: "square.stack"
        case .playlist: "music.note.list"
        case .artist: "person.fill"
        }
    }

    private static func placeholderColors(for item: HomeSectionItem) -> [NSColor] {
        if case let .playlist(playlist) = item, let hex = playlist.description, hex.hasPrefix("#"), let color = Color(hex: hex) {
            let base = NSColor(color)
            return [base, base.withAlphaComponent(0.7)]
        }
        let hue = CGFloat(abs(item.title.hashValue) % 360) / 360
        return [
            NSColor(hue: hue, saturation: 0.6, brightness: 0.5, alpha: 1),
            NSColor(hue: (hue + 0.1).truncatingRemainder(dividingBy: 1), saturation: 0.7, brightness: 0.35, alpha: 1),
        ]
    }
}
