import AppKit
import SwiftUI
import Testing
@testable import Kaset

@Suite(.tags(.model))
@MainActor
struct HomeItemShelfViewTests {
    @Test("Same-ID rating metadata refreshes the glyph and accessibility action")
    func refreshesRatingMetadata() throws {
        let authService = AuthService(webKitManager: MockWebKitManager())
        authService.completeLogin(sapisid: "mock-token")
        let id = UUID().uuidString
        var song = Song(id: id, title: "Track", artists: [], videoId: id, likeStatus: .indifferent)
        let shelf = HomeItemShelfView(contentInset: 20)
        defer { shelf.removeObservers() }
        shelf.apply(Self.configuration(items: [.song(song)], authService: authService))
        let cell = try #require(shelf.cells.first)
        #expect(cell.likeButtonFrame == nil)

        for status in [LikeStatus.like, .indifferent] {
            song.likeStatus = status
            shelf.apply(Self.configuration(items: [.song(song)], authService: authService))
            #expect(shelf.cells.first === cell)
            #expect((cell.likeButtonFrame != nil) == (status == .like))
            #expect(cell.accessibilityCustomActions()?.first?.name == String(localized: status == .like ? "Unlike" : "Like"))
        }
    }

    @Test("A new track theme redraws the titles and captions of cards already on screen")
    func recolorsCaptions() async throws {
        let model = try CaptionThemeModel(theme: Self.theme(red: 0.9, blue: 0.1))
        let host = NSHostingView(rootView: CaptionThemeShelf(model: model, items: Self.items(count: 1)))
        host.frame = NSRect(x: 0, y: 0, width: 400, height: 300)
        let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer { window.close() }
        host.layoutSubtreeIfNeeded()
        let cell = try #require(Self.firstCell(in: host))

        let updated = try Self.theme(red: 0.1, blue: 0.9)
        let original = try Self.drawnCaption(of: cell)
        #expect(try Self.drawnCaption(of: cell) === original)
        model.theme = updated
        for _ in 0 ..< 40 where cell.card?.caption != updated.secondary.nsColor {
            try? await Task.sleep(for: .milliseconds(25))
            host.layoutSubtreeIfNeeded()
        }
        #expect(cell.card?.caption == updated.secondary.nsColor)
        #expect(cell.card?.heading == updated.primary.nsColor)
        #expect(try Self.drawnCaption(of: cell) !== original)
    }

    @Test("RTL shelves start at the leading edge in reading order and stay there through resizes")
    func rightToLeftLayout() throws {
        let shelf = Self.shelf(width: 0, layoutDirection: .rightToLeft)
        defer { shelf.removeObservers() }
        let first = try #require(shelf.cells.first)
        let last = try #require(shelf.cells.last)
        for width: CGFloat in [320, 480, 280] {
            Self.resize(shelf, to: width)
            #expect(first.frame.maxX == shelf.scrollView.contentView.bounds.maxX - 20)
        }
        #expect(first.frame.minX > last.frame.minX && last.frame.minX == 20)
        #expect(shelf.scrollView.contentView.bounds.minX > 0)

        let short = Self.shelf(width: 640, layoutDirection: .rightToLeft, items: Self.items(count: 2))
        defer { short.removeObservers() }
        #expect(short.cells.first?.frame.maxX == 620)
        #expect(short.scrollView.contentView.bounds.minX == 0)
        Self.resize(short, to: 720)
        #expect(short.cells.first?.frame.maxX == 700)
    }

    @Test("Arrows wait for the shelf's width, center on the artwork, and never flash on short shelves", arguments: [6, 2])
    func arrowsWaitForWidth(itemCount: Int) {
        let shelf = Self.shelf(width: 0, layoutDirection: .leftToRight, items: Self.items(count: itemCount))
        defer { shelf.removeObservers() }
        let right = shelf.rightArrow
        #expect(!right.isVisible && right.isHidden)

        Self.resize(shelf, to: 640)
        if itemCount > 2 {
            #expect(right.isVisible && !right.isHidden && abs(right.alphaValue - 0.72) < 0.01)
        } else {
            #expect(!right.isVisible && right.isHidden && right.alphaValue == 0)
        }
        #expect(!shelf.leftArrow.isVisible)
        #expect(shelf.leftArrow.frame.midY == HomeItemCell.artworkHeight / 2)
        #expect(right.frame.midY == HomeItemCell.artworkHeight / 2)
    }

    @Test("Paging follows reading direction and preserves its position through resize", arguments: [LayoutDirection.leftToRight, .rightToLeft])
    func pagingAndResize(layoutDirection: LayoutDirection) throws {
        let shelf = Self.shelf(width: 320, layoutDirection: layoutDirection)
        defer { shelf.removeObservers() }
        let first = try #require(shelf.cells.first)
        let isRTL = layoutDirection == .rightToLeft
        let bounds = { shelf.scrollView.contentView.bounds }
        let offset = { isRTL ? first.frame.maxX + 20 - bounds().maxX : bounds().minX }

        let trailingX = bounds().minX + (isRTL ? -272 : 272)
        shelf.page(.trailing)
        #expect(bounds().minX == trailingX && offset() == 272)
        #expect(shelf.leftArrow.isVisible && shelf.rightArrow.isVisible)

        Self.resize(shelf, to: 400)
        #expect(offset() == 272)

        shelf.page(.leading)
        #expect(offset() == 0)
        #expect((isRTL ? shelf.leftArrow : shelf.rightArrow).isVisible)
        #expect(!(isRTL ? shelf.rightArrow : shelf.leftArrow).isVisible)
    }

    @Test("Physical arrows page in the matching visual direction", arguments: [LayoutDirection.leftToRight, .rightToLeft])
    func arrowsPagePhysically(layoutDirection: LayoutDirection) {
        let shelf = Self.shelf(width: 320, layoutDirection: layoutDirection)
        defer { shelf.removeObservers() }
        let isRTL = layoutDirection == .rightToLeft
        let start = shelf.scrollView.contentView.bounds.minX
        #expect((isRTL ? shelf.leftArrow : shelf.rightArrow).accessibilityPerformPress())
        let end = shelf.scrollView.contentView.bounds.minX
        #expect(isRTL ? end < start : end > start)
        #expect((isRTL ? shelf.rightArrow : shelf.leftArrow).isVisible)
    }

    @Test("Only a showing arrow's circle takes clicks and presses, and it is a labeled button")
    func arrowHitTestingAndAccessibility() {
        let shelf = Self.shelf(width: 320, layoutDirection: .leftToRight)
        defer { shelf.removeObservers() }
        var configuration = Self.configuration(items: Self.items())
        configuration.accessibilityLabel = "Quick picks"
        shelf.apply(configuration)
        let right = shelf.rightArrow
        #expect(right.accessibilityRole() == .button)
        #expect(right.accessibilityLabel() == String(localized: "Scroll Quick picks right"))
        #expect(right.accessibilityChildren()?.isEmpty ?? true)

        let center = NSPoint(x: right.frame.midX, y: right.frame.midY)
        #expect(right.hitTest(center) === right)
        #expect(right.hitTest(NSPoint(x: right.frame.minX + 2, y: right.frame.minY + 2)) == nil)
        right.setVisible(false, animated: false)
        #expect(right.hitTest(center) == nil)
        #expect(!right.accessibilityPerformPress())
    }

    @Test("Changing layout direction repositions retained cards and resets to the leading edge")
    func layoutDirectionChanges() throws {
        let items = Self.items()
        let shelf = Self.shelf(width: 320, layoutDirection: .leftToRight, items: items)
        defer { shelf.removeObservers() }
        let first = try #require(shelf.cells.first)

        shelf.apply(Self.configuration(items: items, layoutDirection: .rightToLeft))
        #expect(shelf.cells.first === first)
        #expect(first.frame.maxX == shelf.scrollView.contentView.bounds.maxX - 20)
        #expect(shelf.scrollView.contentView.bounds.minX > 0)

        shelf.apply(Self.configuration(items: items, layoutDirection: .leftToRight))
        #expect(first.frame.minX == 20)
        #expect(shelf.scrollView.contentView.bounds.minX == 0)
    }

    @Test("A scroll gesture keeps its destination through diagonal movement and momentum", arguments: [true, false])
    func scrollGestureDestination(startsVertically: Bool) throws {
        let (shelf, outer) = Self.embeddedShelf()
        defer { shelf.removeObservers() }
        let (major, minor): (Int32, Int32) = (12, 1)
        let events = try [
            Self.scrollEvent(phase: .mayBegin),
            Self.scrollEvent(phase: .began),
            Self.scrollEvent(x: startsVertically ? 0 : major, y: startsVertically ? major : 0, phase: .changed),
            Self.scrollEvent(x: startsVertically ? 8 : minor, y: startsVertically ? minor : 8, phase: .changed),
            Self.scrollEvent(phase: .ended),
            Self.scrollEvent(x: startsVertically ? 4 : minor, y: startsVertically ? minor : 4, momentum: .begin),
            Self.scrollEvent(momentum: .end),
        ]
        events.forEach { shelf.scrollView.documentView?.scrollWheel(with: $0) }
        #expect(outer.scrollEvents == (startsVertically ? events : []))
    }

    @Test("Cancellation, empty gestures, and wheel events do not retain a previous scroll destination")
    func scrollGestureDestinationResets() throws {
        let (shelf, outer) = Self.embeddedShelf()
        defer { shelf.removeObservers() }
        let document = try #require(shelf.scrollView.documentView)
        let vertical = try [Self.scrollEvent(y: 12, phase: .began), Self.scrollEvent(phase: .cancelled)]
        vertical.forEach(document.scrollWheel)
        #expect(outer.scrollEvents == vertical)
        outer.scrollEvents = []

        try [
            Self.scrollEvent(phase: .mayBegin),
            Self.scrollEvent(phase: .began),
            Self.scrollEvent(phase: .ended),
            Self.scrollEvent(x: 12, phase: .began),
            Self.scrollEvent(phase: .ended),
        ].forEach(document.scrollWheel)
        #expect(outer.scrollEvents.isEmpty)

        let wheel = try Self.scrollEvent(y: 12)
        document.scrollWheel(with: wheel)
        try document.scrollWheel(with: Self.scrollEvent(x: 12))
        #expect(outer.scrollEvents == [wheel])
    }

    @Test("Scroll gestures that start on an arrow route like the shelf's own")
    func arrowScrollRouting() throws {
        let (shelf, outer) = Self.embeddedShelf()
        defer { shelf.removeObservers() }
        let vertical = try [Self.scrollEvent(y: 12, phase: .began), Self.scrollEvent(phase: .ended)]
        vertical.forEach(shelf.rightArrow.scrollWheel)
        #expect(outer.scrollEvents == vertical)
        outer.scrollEvents = []
        try shelf.rightArrow.scrollWheel(with: Self.scrollEvent(x: 12))
        #expect(outer.scrollEvents.isEmpty)
    }

    private static func embeddedShelf() -> (HomeItemShelfView, HomeItemTestScrollView) {
        let shelf = Self.shelf(width: 320, layoutDirection: .leftToRight)
        let outer = HomeItemTestScrollView(frame: NSRect(x: 0, y: 0, width: 320, height: 300))
        let page = NSView(frame: NSRect(x: 0, y: 0, width: 320, height: 1200))
        page.addSubview(shelf)
        outer.documentView = page
        return (shelf, outer)
    }

    private static func scrollEvent(x: Int32 = 0, y: Int32 = 0, phase: CGScrollPhase? = nil, momentum: CGMomentumScrollPhase? = nil) throws -> NSEvent {
        let event = try #require(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: y, wheel2: x, wheel3: 0))
        event.setIntegerValueField(.scrollWheelEventScrollPhase, value: Int64(phase?.rawValue ?? 0))
        event.setIntegerValueField(.scrollWheelEventMomentumPhase, value: Int64(momentum?.rawValue ?? 0))
        return try #require(NSEvent(cgEvent: event))
    }

    private static func items(count: Int = 6) -> [HomeSectionItem] {
        (0 ..< count).map { .song(Song(id: "shelf-\($0)", title: "Track \($0)", artists: [], videoId: "shelf-\($0)")) }
    }

    private static func configuration(
        items: [HomeSectionItem],
        layoutDirection: LayoutDirection = .leftToRight,
        authService: AuthService? = nil
    ) -> HomeItemShelfView.Configuration {
        var configuration = HomeItemShelfView.Configuration(items: items)
        configuration.environment.layoutDirection = layoutDirection
        configuration.environment[AuthService.self] = authService
        return configuration
    }

    private static func shelf(width: CGFloat, layoutDirection: LayoutDirection, items: [HomeSectionItem] = Self.items()) -> HomeItemShelfView {
        let shelf = HomeItemShelfView(contentInset: 20)
        let original = shelf.scrollView.contentView
        let clipView = HomeItemTestClipView(frame: .zero)
        clipView.postsBoundsChangedNotifications = original.postsBoundsChangedNotifications
        clipView.postsFrameChangedNotifications = original.postsFrameChangedNotifications
        let documentView = shelf.scrollView.documentView
        shelf.scrollView.contentView = clipView
        shelf.scrollView.documentView = documentView
        Self.resize(shelf, to: width)
        shelf.apply(Self.configuration(items: items, layoutDirection: layoutDirection))
        shelf.installObservers()
        return shelf
    }

    private static func theme(red: Double, blue: Double) throws -> DeepColorTheme {
        let color = OKLabColor(red: red, green: 0.1, blue: blue)
        let palette = try #require(ArtworkPalette(swatches: [.init(color: color, share: 1)]))
        return DeepColorTheme(palette: palette, depth: .ambient, colorScheme: .dark)
    }

    private static func drawnCaption(of cell: HomeItemCell) throws -> AnyObject {
        cell.displayIfNeeded()
        let layer = try #require(cell.layer?.sublayers?.first { $0.frame.minY == HomeItemCell.artworkHeight })
        return try #require(layer.contents) as AnyObject
    }

    private static func firstCell(in view: NSView) -> HomeItemCell? {
        (view as? HomeItemCell) ?? view.subviews.lazy.compactMap(self.firstCell).first
    }

    private static func resize(_ shelf: HomeItemShelfView, to width: CGFloat) {
        shelf.frame = NSRect(x: 0, y: 0, width: width, height: HomeItemCell.height)
        shelf.needsLayout = true
        shelf.layoutSubtreeIfNeeded()
    }
}

extension HomeItemShelfViewTests {
    @Test("Scale changes reflow retained cards and render captions at the screen resolution")
    func scaleChangesRedrawCaptions() throws {
        let items = Self.items(count: 2)
        let shelf = Self.shelf(width: 400, layoutDirection: .leftToRight, items: items)
        defer { shelf.removeObservers() }
        let first = try #require(shelf.cells.first)
        for scale in MainWindowScale.allCases {
            var configuration = Self.configuration(items: items)
            configuration.environment.mainWindowScale = scale
            shelf.apply(configuration)
            shelf.frame.size.height = scale.scaled(HomeItemCell.height)
            shelf.layoutSubtreeIfNeeded()
            #expect(shelf.cells.first === first)
            let side = scale.scaled(160)
            #expect(first.frame.size == CGSize(width: side, height: scale.scaled(220)))
            #expect(first.focusRingMaskBounds.height == side)
            #expect(shelf.rightArrow.frame.midY == side / 2)
            let card = try #require(first.card)
            let bitmap = try #require(HomeItemCardArt.textImage(card.text, appearance: first.effectiveAppearance, scale: 2))
            #expect(bitmap.width == Int(side * 2))
            #expect(bitmap.height == Int(scale.scaled(60) * 2))
        }
    }
}

@MainActor
@Observable
private final class CaptionThemeModel {
    var theme: DeepColorTheme

    init(theme: DeepColorTheme) {
        self.theme = theme
    }
}

private struct CaptionThemeShelf: View {
    let model: CaptionThemeModel
    let items: [HomeSectionItem]

    var body: some View {
        HomeItemShelfSection(
            section: HomeSection(id: "shelf", title: "Shelf", items: self.items),
            contentInset: 20,
            actions: HomeItemShelfActions(activate: { _ = $0 }, playPlaylist: { _ in nil }, contextMenu: nil)
        )
        .environment(\.deepColorTheme, self.model.theme)
    }
}

@MainActor
private final class HomeItemTestClipView: NSClipView {
    override func animator() -> Self {
        self
    }
}

@MainActor
private final class HomeItemTestScrollView: NSScrollView {
    var scrollEvents: [NSEvent] = []

    override func scrollWheel(with event: NSEvent) {
        self.scrollEvents.append(event)
    }
}
