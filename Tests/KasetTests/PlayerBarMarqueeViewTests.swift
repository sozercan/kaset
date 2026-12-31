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

    private static func attached(_ view: PlayerBarMarqueeView) -> NSWindow {
        _ = NSApplication.shared
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 80, height: 40), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView?.addSubview(view)
        window.orderFrontRegardless()
        Self.spin { view.window?.occlusionState.contains(.visible) == true }
        view.layout()
        return window
    }

    private static func isAnimating(_ view: PlayerBarMarqueeView) -> Bool {
        view.layer?.sublayers?.contains { $0.animation(forKey: PlayerBarMarqueeView.scrollAnimationKey) != nil } == true
            && view.layer?.mask?.animation(forKey: PlayerBarMarqueeView.fadeAnimationKey) != nil
    }

    private static func spin(until isReady: () -> Bool) {
        let deadline = Date().addingTimeInterval(2)
        while !isReady(), Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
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

    @Test("The marquee stops animating while the window is ordered out and resumes when it is visible again")
    func suspendsWhileWindowHidden() {
        let view = Self.configuredView()
        let window = Self.attached(view)
        #expect(Self.isAnimating(view))

        window.orderOut(nil)
        Self.spin { !Self.isAnimating(view) }
        #expect(!Self.isAnimating(view))
        #expect(view.window === window)

        window.orderFrontRegardless()
        Self.spin { Self.isAnimating(view) }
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
