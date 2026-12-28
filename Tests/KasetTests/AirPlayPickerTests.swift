import AppKit
import Testing
import WebKit
@testable import Kaset

@Suite("AirPlay picker anchoring", .serialized, .tags(.service))
@MainActor
struct AirPlayPickerTests {
    enum PickerCancellation: CaseIterable {
        case play, stop, replacement, connected, tearDown
    }

    @Test("Music and YouTube pickers use the button position in flipped and unflipped windows", arguments: [true, false], [true, false])
    func anchorsPickerAtControl(isFlipped: Bool, isYouTube: Bool) throws {
        let window = NSWindow(
            contentRect: NSRect(x: 100, y: 200, width: 640, height: 480),
            styleMask: [.titled, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let contentView = PickerContentView(frame: .zero)
        contentView.usesFlippedCoordinates = isFlipped
        window.contentView = contentView
        let webView = PickerWebView()
        contentView.addSubview(webView)
        webView.frame = isYouTube
            ? NSRect(x: 20, y: 50, width: 600, height: 360)
            : NSRect(x: 639, y: 479, width: 1, height: 1)
        let controlPosition = NSPoint(x: 90, y: 42)
        let screenPoint = window.convertPoint(toScreen: contentView.convert(controlPosition, to: nil))

        if isYouTube {
            let watch = YouTubeWatchWebView.makeTestInstance(webView: webView)
            defer { watch.tearDown() }
            let player = YouTubePlayerService(playbackController: watch)
            player.showAirPlayPicker(at: screenPoint)
        } else {
            let singleton = SingletonPlayerWebView(webView: webView, isApplicationHidden: { false })
            defer { singleton.tearDown() }
            singleton.showAirPlayPicker(at: screenPoint)
        }

        let event = try #require(webView.anchorEvent)
        #expect(event.locationInWindow == controlPosition)
        #expect(event.type == .leftMouseUp)
        #expect(event.clickCount == 0)
        #expect(webView.actions == ["mouse-up", "picker"])
    }

    @Test("The mini-player picker keeps an in-window button and centers an outside anchor", arguments: [true, false])
    func anchorsPickerInsideMiniPlayer(isButtonInWindow: Bool) throws {
        let window = NSWindow(
            contentRect: NSRect(x: 400, y: 200, width: 320, height: 184),
            styleMask: [.titled, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.identifier = NSUserInterfaceItemIdentifier(AccessibilityID.MiniPlayer.container)
        let contentView = NSView(frame: .zero)
        window.contentView = contentView
        let webView = PickerWebView()
        contentView.addSubview(webView)
        webView.frame = CGRect(x: 0, y: 0, width: 1, height: 1)
        let button = CGPoint(x: isButtonInWindow ? 90 : -200, y: 42)
        let screenPoint = window.convertPoint(toScreen: contentView.convert(button, to: nil))
        let singleton = SingletonPlayerWebView(webView: webView, isApplicationHidden: { false })
        defer { singleton.tearDown() }

        singleton.showAirPlayPicker(at: screenPoint)

        let event = try #require(webView.anchorEvent)
        let center = CGPoint(x: contentView.bounds.midX, y: contentView.bounds.midY)
        #expect(event.locationInWindow == (isButtonInWindow ? button : center))
        #expect(webView.actions == ["mouse-up", "picker"])
    }

    @Test("Music picker requested while hidden opens once when the application unhides")
    func defersMusicPickerUntilApplicationUnhides() {
        let webView = PickerWebView()
        var isApplicationHidden = true
        let singleton = SingletonPlayerWebView(webView: webView, isApplicationHidden: { isApplicationHidden })
        defer { singleton.tearDown() }

        singleton.showAirPlayPicker(at: nil)
        #expect(webView.actions.isEmpty)

        isApplicationHidden = false
        NotificationCenter.default.post(name: NSApplication.didUnhideNotification, object: nil)
        #expect(webView.actions == ["picker"])

        NotificationCenter.default.post(name: NSApplication.didUnhideNotification, object: nil)
        #expect(webView.actions == ["picker"])
    }

    @Test("Music picker waits for its own minimized window to return and opens once", arguments: [false, true])
    func defersMusicPickerUntilHostWindowReturns(isAirPlayConnected: Bool) throws {
        let window = PickerHostWindow(
            contentRect: NSRect(x: 100, y: 200, width: 640, height: 480), styleMask: [.titled], backing: .buffered, defer: false
        )
        let otherWindow = NSWindow()
        window.isReleasedWhenClosed = false
        otherWindow.isReleasedWhenClosed = false
        defer {
            window.close()
            otherWindow.close()
        }
        let webView = PickerWebView()
        window.contentView?.addSubview(webView)
        window.simulatesMiniaturizedWindow = true
        let singleton = SingletonPlayerWebView(webView: webView, isApplicationHidden: { false })
        defer { singleton.tearDown() }
        let player = PlayerService()
        player.webPlayer = singleton
        player.binding = .loaded(MusicWebLoad(videoId: "first", startAt: 0, wantsPlayback: false))
        player.state = .paused
        singleton.bind(player: player, webKitManager: .makeTestInstance())
        player.webAirPlayChanged(isConnected: isAirPlayConnected)

        singleton.showAirPlayPicker(at: nil)
        try #require(webView.actions.isEmpty)
        NotificationCenter.default.post(name: NSApplication.didUnhideNotification, object: nil)
        #expect(webView.actions.isEmpty)

        window.simulatesMiniaturizedWindow = false
        NotificationCenter.default.post(name: NSWindow.didDeminiaturizeNotification, object: otherWindow)
        #expect(webView.actions.isEmpty)

        NotificationCenter.default.post(name: NSWindow.didDeminiaturizeNotification, object: window)
        NotificationCenter.default.post(name: NSWindow.didDeminiaturizeNotification, object: window)
        #expect(webView.actions == ["picker"])
    }

    @Test("An obsolete music picker request does not open on unhide", arguments: PickerCancellation.allCases)
    func dropsObsoleteMusicPicker(cancellation: PickerCancellation) {
        let webView = PickerWebView()
        var isApplicationHidden = true
        let singleton = SingletonPlayerWebView(webView: webView, isApplicationHidden: { isApplicationHidden })
        defer { singleton.tearDown() }
        let player = PlayerService()
        player.webPlayer = singleton
        player.binding = .loaded(MusicWebLoad(videoId: "first", startAt: 0, wantsPlayback: false))
        player.state = .paused
        singleton.bind(player: player, webKitManager: .makeTestInstance())

        singleton.showAirPlayPicker(at: nil)
        switch cancellation {
        case .play: player.transport.resume()
        case .stop: player.transport.stop()
        case .replacement: player.binding = .loaded(MusicWebLoad(videoId: "second", startAt: 0, wantsPlayback: false))
        case .connected: player.webAirPlayChanged(isConnected: true)
        case .tearDown: singleton.tearDown()
        }

        isApplicationHidden = false
        NotificationCenter.default.post(name: NSApplication.didUnhideNotification, object: nil)
        #expect(webView.actions.isEmpty)
    }
}

@MainActor
private final class PickerHostWindow: NSWindow {
    var simulatesMiniaturizedWindow = false
    override var isMiniaturized: Bool {
        self.simulatesMiniaturizedWindow
    }
}

@MainActor
private final class PickerContentView: NSView {
    var usesFlippedCoordinates = false
    override var isFlipped: Bool {
        self.usesFlippedCoordinates
    }
}

@MainActor
private final class PickerWebView: WKWebView {
    var anchorEvent: NSEvent?
    var actions: [String] = []

    override func mouseUp(with event: NSEvent) {
        self.anchorEvent = event
        self.actions.append("mouse-up")
    }

    override func evaluateJavaScript(
        _ javaScriptString: String,
        completionHandler: (@MainActor @Sendable (Any?, (any Error)?) -> Void)? = nil
    ) {
        if javaScriptString.contains("webkitShowPlaybackTargetPicker") {
            self.actions.append("picker")
        }
        completionHandler?(nil, nil)
    }
}
