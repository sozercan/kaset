import AppKit
import Testing
@testable import Kaset

@MainActor
struct YouTubeWatchSurfaceOwnershipTests {
    @Test("A late outgoing Shorts host cannot reclaim the selected surface")
    func lateOutgoingShortsHostCannotReclaimSelectedSurface() {
        let surface = NSView()
        let firstContainer = NSView()
        let secondContainer = NSView()

        #expect(YouTubeWatchSurfaceAttachment.claim(
            surface: surface,
            in: firstContainer,
            expectedVideoId: "short-a",
            currentVideoId: "short-a"
        ))
        #expect(YouTubeWatchSurfaceAttachment.claim(
            surface: surface,
            in: secondContainer,
            expectedVideoId: "short-b",
            currentVideoId: "short-b"
        ))
        #expect(!YouTubeWatchSurfaceAttachment.claim(
            surface: surface,
            in: firstContainer,
            expectedVideoId: "short-a",
            currentVideoId: "short-b"
        ))
        #expect(!YouTubeWatchSurfaceAttachment.claim(
            surface: surface,
            in: firstContainer,
            expectedVideoId: "short-a",
            currentVideoId: nil
        ))

        #expect(surface.superview === secondContainer)
        #expect(!firstContainer.subviews.contains { $0 === surface })
    }

    @Test("Unscoped watch and floating hosts retain existing handoff behavior")
    func unscopedHostsCanClaimSurface() {
        let surface = NSView()
        let watchContainer = NSView()
        let floatingContainer = NSView()

        #expect(YouTubeWatchSurfaceAttachment.claim(
            surface: surface,
            in: watchContainer,
            expectedVideoId: nil,
            currentVideoId: nil
        ))
        #expect(YouTubeWatchSurfaceAttachment.claim(
            surface: surface,
            in: floatingContainer,
            expectedVideoId: nil,
            currentVideoId: "current-video"
        ))
        #expect(surface.superview === floatingContainer)
    }

    @Test("A detached container cannot steal the surface from a windowed container")
    func detachedContainerCannotStealWindowedSurface() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 360),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.alphaValue = 0.01
        defer {
            window.contentView = nil
            window.close()
        }

        let liveContainer = YouTubeWatchContainerView(frame: NSRect(x: 0, y: 0, width: 640, height: 360))
        let detachedContainer = YouTubeWatchContainerView(frame: .zero)
        let surface = NSView()
        window.contentView?.addSubview(liveContainer)

        #expect(YouTubeWatchSurfaceAttachment.claim(
            surface: surface,
            in: liveContainer,
            expectedVideoId: "video-a",
            currentVideoId: "video-a"
        ))
        #expect(!YouTubeWatchSurfaceAttachment.claim(
            surface: surface,
            in: detachedContainer,
            expectedVideoId: "video-a",
            currentVideoId: "video-a"
        ))
        #expect(!YouTubeWatchSurfaceAttachment.claim(
            surface: surface,
            in: detachedContainer,
            expectedVideoId: nil,
            currentVideoId: "video-a"
        ))
        #expect(surface.superview === liveContainer)
        #expect(surface.window === window)
    }

    @Test("A container moving into a window can reclaim a surface held by a detached container")
    func windowedContainerReclaimsFromDetachedContainer() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 360),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.alphaValue = 0.01
        defer {
            window.contentView = nil
            window.close()
        }

        let detachedContainer = YouTubeWatchContainerView(frame: .zero)
        let liveContainer = YouTubeWatchContainerView(frame: NSRect(x: 0, y: 0, width: 640, height: 360))
        let surface = NSView()

        #expect(YouTubeWatchSurfaceAttachment.claim(
            surface: surface,
            in: detachedContainer,
            expectedVideoId: "video-a",
            currentVideoId: "video-a"
        ))
        window.contentView?.addSubview(liveContainer)
        #expect(YouTubeWatchSurfaceAttachment.claim(
            surface: surface,
            in: liveContainer,
            expectedVideoId: "video-a",
            currentVideoId: "video-a"
        ))
        #expect(surface.superview === liveContainer)
        #expect(surface.window === window)
    }

    @Test("Moving an active container into a window triggers its reattachment callback")
    func movingContainerToWindowTriggersCallback() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 360),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.alphaValue = 0.01
        defer {
            window.contentView = nil
            window.close()
        }

        let container = YouTubeWatchContainerView(frame: NSRect(x: 0, y: 0, width: 640, height: 360))
        var moveCount = 0
        container.onMoveToWindow = { moveCount += 1 }
        window.contentView?.addSubview(container)
        #expect(moveCount == 1)

        container.removeFromSuperview()
        #expect(moveCount == 1)
    }
}
