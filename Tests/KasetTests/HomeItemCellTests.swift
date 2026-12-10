import AppKit
import SwiftUI
import Testing
@testable import Kaset

@Suite(.tags(.model))
@MainActor
struct HomeItemCellTests {
    @Test("Text with color emoji opts out of the grayscale text bitmap")
    func colorGlyphDetection() {
        for text in ["Summer 🌴", "Sunny \u{2600}\u{FE0F}", "\u{1F399} Daily Mix", "Hot \u{1F336}"] {
            #expect(HomeItemCardArt.mayContainColorGlyphs(text))
        }
        for text in ["Hot Hits", "#1 Hits © 2026", "Ça va ♥"] {
            #expect(!HomeItemCardArt.mayContainColorGlyphs(text))
        }
    }

    @Test("Video songs render wide with a unique wide-first thumbnail list; everything else is square")
    func videoSongsRenderWide() {
        #expect(HomeItemCard.width(for: .song(Self.song())) == 160)
        #expect(HomeItemCard.width(for: .song(Self.song(musicVideoType: .atv))) == 160)
        #expect(HomeItemCard.width(for: .song(Self.song(artists: "1.2M views"))) == 284)
        #expect(HomeItemCard.width(for: .album(Album(id: "al", title: "Album", artists: nil, thumbnailURL: nil, year: nil, trackCount: nil))) == 160)
        let video = Self.song(musicVideoType: .omv)
        let urls = HomeItemArtworkLayers.thumbnailURLs(for: .song(video))
        #expect(HomeItemCard.width(for: .song(video)) == 284)
        #expect(Set(urls).count == urls.count)
        #expect(urls.first.map { $0 == video.wideHighQualityThumbnailURL } ?? true)
    }

    @Test("Reconfiguring keeps hover and refreshes the accessibility label and actions")
    func reconfigureRefreshesAccessibility() {
        let cell = HomeItemCell(frame: .zero)
        cell.configure(Self.card(.song(Self.song(title: "Original")), rank: 3))
        #expect(cell.accessibilityRole() == .button)
        cell.setHovered(true, animated: false)
        #expect(cell.likeButtonFrame == nil)

        cell.configure(Self.card(.song(Self.song(title: "Updated", artists: "Band", isExplicit: true)), rank: 3))
        #expect(cell.isHovered)
        let label = cell.accessibilityLabel() ?? ""
        #expect(["Updated", "Band", "Explicit"].allSatisfy(label.contains))

        let playlist = HomeSectionItem.playlist(Playlist(id: "playlist", title: "Playlist", description: nil, thumbnailURL: nil, trackCount: nil))
        var plays = 0
        for play: (() -> Void)? in [nil, { plays += 1 }, nil] {
            cell.configure(Self.card(playlist, play: play))
            let actions = cell.accessibilityCustomActions() ?? []
            #expect(actions.count == (play == nil ? 0 : 1))
            _ = actions.first?.handler?()
        }
        #expect(plays == 1)
    }

    @Test("Moving hover between cards releases each inactive play host")
    func releasesPlayOverlayAfterHover() {
        let cells = (0 ..< 3).map { index in
            let cell = HomeItemCell(frame: .zero)
            cell.configure(Self.card(.song(Self.song(id: "hover-\(index)"))))
            return cell
        }
        for cell in cells {
            cell.setHovered(true, animated: false)
            #expect(cells.reduce(0) { $0 + $1.subviews.count } == 1)
            cell.setHovered(false, animated: false)
            #expect(cells.map(\.subviews.count) == [0, 0, 0])
        }
    }

    @Test("Native glyphs keep their point size when the display scale changes")
    func glyphBackingScaleChanges() throws {
        let (cell, window) = Self.hostedCell(Self.card(.song(Self.song()), likes: true))
        defer { window.close() }
        cell.setLiked(true)
        var placeholderSize: NSSize?
        for scale: CGFloat in [2, 1, 2] {
            window.simulatedScale = scale
            cell.viewDidChangeBackingProperties()
            cell.layoutSubtreeIfNeeded()
            let layers = Self.layers(in: cell.layer)
            let like = try #require(layers.first { $0.contentsGravity == .center && $0.bounds.width == 22 })
            #expect(like.contentsScale == scale)
            let likeImage = try Self.image(in: like)
            #expect(CGFloat(likeImage.width) / scale == 22)
            let placeholder = try #require(layers.first { $0.contentsGravity == .center && $0.bounds.width == 160 })
            let image = try Self.image(in: placeholder)
            let size = NSSize(width: CGFloat(image.width) / placeholder.contentsScale, height: CGFloat(image.height) / placeholder.contentsScale)
            #expect(placeholderSize.map { $0 == size } ?? true)
            placeholderSize = size
        }
    }

    @Test("Tab moves focus to Like so activation keys like the song instead of opening the card", arguments: [UInt16(36), 76, 49])
    func keyboardLikeFocus(activationKey: UInt16) async throws {
        let manager = SongLikeStatusManager.shared
        let client = MockYTMusicClient()
        let originalClient = manager.currentClient
        manager.setClient(client)
        defer {
            manager.clearCache()
            manager.setClient(originalClient)
        }
        let songID = UUID().uuidString
        let cell = HomeItemCell(frame: .zero)
        cell.configure(Self.card(.song(Self.song(id: songID)), likes: true))
        var activations = 0
        cell.activateAction = { activations += 1 }

        try cell.keyDown(with: Self.keyEvent(48))
        #expect(cell.likeButtonFrame != nil)
        #expect(cell.focusRingMaskBounds == cell.likeButtonFrame)
        try cell.keyDown(with: Self.keyEvent(activationKey))
        #expect(activations == 0)
        #expect(manager.status(for: songID) == .like)
        for _ in 0 ..< 40 where manager.hasPendingRating(for: songID) {
            try? await Task.sleep(for: .milliseconds(25))
        }
        #expect(client.rateSongVideoIds == [songID])
        #expect(client.rateSongRatings == [.like])

        try cell.keyDown(with: Self.keyEvent(48, modifiers: [.shift]))
        try cell.keyDown(with: Self.keyEvent(activationKey))
        #expect(activations == 1)

        try cell.keyDown(with: Self.keyEvent(48))
        cell.configure(Self.card(.song(Self.song()), likes: false))
        #expect(cell.likeButtonFrame == nil)
        try cell.keyDown(with: Self.keyEvent(activationKey))
        #expect(activations == 2)
    }

    @Test("Only an unmodified Space aimed at the focused cell is claimed before menu shortcuts")
    func spaceKeyEquivalent() throws {
        let (cell, window) = Self.hostedCell(Self.card(.song(Self.song())))
        defer { window.close() }
        var activations = 0
        cell.activateAction = { activations += 1 }
        window.simulatedFirstResponder = cell
        #expect(try cell.performKeyEquivalent(with: Self.keyEvent(49)))
        #expect(try !cell.performKeyEquivalent(with: Self.keyEvent(49, modifiers: [.command])))
        window.simulatedFirstResponder = NSResponder()
        #expect(try !cell.performKeyEquivalent(with: Self.keyEvent(49)))
        #expect(activations == 1)
    }

    @Test("RTL cards mirror text, rating controls, and chart ranks after an in-place direction change")
    func layoutDirectionMirrorsCard() throws {
        let (cell, window) = Self.hostedCell(nil)
        defer { window.close() }
        for direction in [LayoutDirection.leftToRight, .rightToLeft, .leftToRight] {
            cell.needsLayout = false
            cell.needsDisplay = false
            var environment = EnvironmentValues()
            environment.layoutDirection = direction
            cell.configure(Self.card(.song(Self.song(title: "Track", isExplicit: true)), rank: 1, likes: true, environment: environment))
            cell.setLiked(true)
            #expect(cell.needsLayout && cell.needsDisplay)
            cell.layoutSubtreeIfNeeded()

            let isRTL = direction == .rightToLeft
            let likeFrame = try #require(cell.likeButtonFrame)
            #expect(likeFrame.minX == (isRTL ? 6 : 132))
            let layers = Self.layers(in: cell.layer)
            #expect(layers.contains { $0.contentsGravity == .center && $0.frame == likeFrame })
            let rank = try #require(layers.first { [.topLeft, .topRight].contains($0.contentsGravity) })
            _ = try Self.image(in: rank)
            #expect(rank.contentsGravity == (isRTL ? .topRight : .topLeft) && rank.frame.minX == (isRTL ? 0 : 8))

            let (ink, width) = try Self.textInkBounds(cell)
            #expect(isRTL ? ink.lowerBound > width / 2 && ink.upperBound >= width - 3 : ink.lowerBound <= 2 && ink.upperBound < width / 2)
        }
    }

    @Test("Loaded video artwork retains its backdrop while square artwork hides it", arguments: [MusicVideoType.omv, .atv])
    func loadedArtworkBackdrop(videoType: MusicVideoType) async throws {
        let id = UUID().uuidString
        let song = Song(id: id, title: "Track", artists: [], thumbnailURL: URL(string: "https://example.com/\(id).png"), videoId: id, musicVideoType: videoType)
        let item = HomeSectionItem.song(song)
        let url = try #require(HomeItemArtworkLayers.thumbnailURLs(for: item).first)
        let diskPath = ImageCache.shared.fileURL(for: url)
        try Self.artworkData().write(to: diskPath)
        defer { try? FileManager.default.removeItem(at: diskPath) }
        let size = NSSize(width: HomeItemCard.width(for: item), height: HomeItemCell.artworkHeight)
        try #require(await ImageCache.shared.image(for: url, targetSize: size) != nil)

        let cell = HomeItemCell(frame: NSRect(x: 0, y: 0, width: size.width, height: HomeItemCell.height))
        cell.configure(Self.card(item))
        cell.layoutSubtreeIfNeeded()
        let layers = Self.layers(in: cell.layer)
        let image = try #require(layers.first { $0.contentsGravity == (item.isVideoSong ? .resizeAspect : .resizeAspectFill) })
        #expect(image.contents != nil && !image.isHidden)
        let backdrop = try #require(layers.compactMap { $0 as? CAGradientLayer }.first)
        #expect(backdrop.isHidden == !item.isVideoSong)
    }

    private static func song(id: String = "v1", title: String = "Song", artists: String = "Artist", musicVideoType: MusicVideoType? = nil, isExplicit: Bool = false) -> Song {
        Song(id: id, title: title, artists: [Artist(id: "a1", name: artists)], videoId: id, musicVideoType: musicVideoType, isExplicit: isExplicit)
    }

    private static func card(
        _ item: HomeSectionItem,
        rank: Int? = nil,
        likes: Bool = false,
        play: (() -> Void)? = nil,
        environment: EnvironmentValues = EnvironmentValues()
    ) -> HomeItemCard {
        HomeItemCard(item: item, rank: rank, allowsLikeActions: likes, playlistPlayAction: play, environment: environment)
    }

    private static func hostedCell(_ card: HomeItemCard?) -> (HomeItemCell, HomeItemTestWindow) {
        let cell = HomeItemCell(frame: NSRect(x: 0, y: 0, width: 160, height: HomeItemCell.height))
        if let card {
            cell.configure(card)
        }
        let window = HomeItemTestWindow(contentRect: cell.frame, styleMask: .borderless, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = cell
        return (cell, window)
    }

    private static func textInkBounds(_ cell: HomeItemCell) throws -> (ink: ClosedRange<Int>, width: Int) {
        let bitmap = try #require(cell.bitmapImageRepForCachingDisplay(in: cell.bounds))
        cell.cacheDisplay(in: cell.bounds, to: bitmap)
        let scale = CGFloat(bitmap.pixelsHigh) / cell.bounds.height
        let inked = (Int(HomeItemCell.artworkHeight * scale) ..< bitmap.pixelsHigh).flatMap { y in
            (0 ..< bitmap.pixelsWide).filter { (bitmap.colorAt(x: $0, y: y)?.alphaComponent ?? 0) > 0.1 }
        }
        return try (#require(inked.min()) ... #require(inked.max()), bitmap.pixelsWide)
    }

    private static func artworkData() throws -> Data {
        let image = NSImage(size: NSSize(width: 32, height: 32))
        image.lockFocus()
        NSColor.systemBlue.setFill()
        NSRect(x: 0, y: 0, width: 32, height: 32).fill()
        image.unlockFocus()
        let bitmap = try #require(image.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)))
        return try #require(bitmap.representation(using: .png, properties: [:]))
    }

    private static func layers(in layer: CALayer?) -> [CALayer] {
        guard let layer else { return [] }
        return [layer] + (layer.sublayers ?? []).flatMap { Self.layers(in: $0) }
    }

    private static func image(in layer: CALayer) throws -> CGImage {
        let contents = try #require(layer.contents)
        try #require(CFGetTypeID(contents as CFTypeRef) == CGImage.typeID)
        return unsafeBitCast(contents as AnyObject, to: CGImage.self)
    }

    private static func keyEvent(_ keyCode: UInt16, modifiers: NSEvent.ModifierFlags = []) throws -> NSEvent {
        let characters = keyCode == 48 ? "\t" : keyCode == 49 ? " " : "\r"
        return try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0,
            windowNumber: 0, context: nil, characters: characters, charactersIgnoringModifiers: characters,
            isARepeat: false, keyCode: keyCode
        ))
    }
}

@MainActor
private final class HomeItemTestWindow: NSWindow {
    var simulatedScale: CGFloat = 2
    var simulatedFirstResponder: NSResponder?

    override var backingScaleFactor: CGFloat {
        self.simulatedScale
    }

    override var firstResponder: NSResponder? {
        self.simulatedFirstResponder ?? super.firstResponder
    }
}
