import AppKit
import Testing
@testable import Kaset

@Suite("Player bar marquee view")
@MainActor
struct PlayerBarMarqueeViewTests {
    private static let overflowingTitle = "A very long player bar title that cannot fit"

    private static func configuredView() -> PlayerBarMarqueeView {
        let view = PlayerBarMarqueeView()
        view.frame = NSRect(x: 0, y: 0, width: 48, height: 16)
        view.configure(PlayerBarMarqueeView.Configuration(
            text: Self.overflowingTitle,
            font: .systemFont(ofSize: 12),
            color: .labelColor,
            reduceMotion: false,
            isRightToLeft: false
        ))
        return view
    }

    private static func attached(_ view: PlayerBarMarqueeView) -> OcclusionTestWindow {
        let window = OcclusionTestWindow(contentRect: NSRect(x: 0, y: 0, width: 80, height: 40), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView?.addSubview(view)
        view.layout()
        return window
    }

    private static func isAnimating(_ view: PlayerBarMarqueeView) -> Bool {
        view.layer?.sublayers?.contains { $0.animation(forKey: PlayerBarMarqueeView.scrollAnimationKey) != nil } == true
            && view.layer?.mask?.animation(forKey: PlayerBarMarqueeView.fadeAnimationKey) != nil
    }

    private static func hasScrollAnimation(_ view: PlayerBarMarqueeView) -> Bool {
        view.layer?.sublayers?.contains { $0.animation(forKey: PlayerBarMarqueeView.scrollAnimationKey) != nil } == true
    }

    private static func hasFadeAnimation(_ view: PlayerBarMarqueeView) -> Bool {
        view.layer?.mask?.animation(forKey: PlayerBarMarqueeView.fadeAnimationKey) != nil
    }

    @Test("The marquee animates once the window is visible")
    func animatesWhenVisible() {
        let view = Self.configuredView()
        view.layout()
        #expect(!Self.isAnimating(view))

        let window = Self.attached(view)
        #expect(Self.isAnimating(view))
        #expect(view.window === window)
        window.close()
    }

    @Test("The marquee stops animating while the window is occluded and resumes when it is visible again")
    func suspendsWhileWindowHidden() {
        let view = Self.configuredView()
        let window = Self.attached(view)
        #expect(Self.isAnimating(view))

        window.setVisibleForTesting(false)
        #expect(!Self.hasScrollAnimation(view))
        #expect(!Self.hasFadeAnimation(view))
        #expect(view.window === window)

        window.setVisibleForTesting(true)
        #expect(Self.isAnimating(view))
        window.close()
    }

    @Test("Reduce Motion leaves the marquee still")
    func reduceMotionStopsAnimation() {
        let view = PlayerBarMarqueeView()
        view.frame = NSRect(x: 0, y: 0, width: 48, height: 16)
        view.configure(PlayerBarMarqueeView.Configuration(
            text: Self.overflowingTitle,
            font: .systemFont(ofSize: 12),
            color: .labelColor,
            reduceMotion: true,
            isRightToLeft: false
        ))
        let window = Self.attached(view)
        #expect(!Self.isAnimating(view))
        #expect(view.window === window)
        window.close()
    }
}
