import Foundation
import Testing
import WebKit
@testable import Kaset

@MainActor
private final class RecordingWebView: WKWebView {
    enum Call: Equatable {
        case script(String)
        case pauseAllMedia
    }

    var calls: [Call] = []

    override func evaluateJavaScript(
        _ javaScriptString: String,
        completionHandler _: (@MainActor @Sendable (Any?, (any Error)?) -> Void)? = nil
    ) {
        self.calls.append(.script(javaScriptString))
    }

    override func pauseAllMediaPlayback(completionHandler _: (@MainActor @Sendable () -> Void)? = nil) {
        self.calls.append(.pauseAllMedia)
    }
}

@Suite("Web playback media pause", .tags(.service))
@MainActor
struct WebPlaybackMediaPauseTests {
    @Test("Teardown runs page cleanup, then pauses every media element natively")
    func teardownUsesNativePause() {
        let webView = RecordingWebView()

        WebPlaybackMediaPause.tearDownPageMedia(in: webView, cleanupScript: "cleanup();")

        #expect(webView.calls == [.script("cleanup();"), .pauseAllMedia])
    }

    @Test("Surviving documents keep their suppression flags and are paused natively")
    func survivingDocumentKeepsSuppressionScript() {
        let webView = RecordingWebView()

        WebPlaybackMediaPause.pauseSurvivingDocumentMedia(
            in: webView,
            suppressionScript: WebPlaybackDocumentGeneration.mediaSuppressionScript
        )

        #expect(webView.calls == [
            .script(WebPlaybackDocumentGeneration.mediaSuppressionScript),
            .pauseAllMedia,
        ])
    }

    @Test(
        "Playback WebView teardowns no longer pause through a video selector",
        arguments: [
            "Sources/Kaset/Views/MiniPlayerWebView.swift",
            "Sources/Kaset/Views/YouTube/YouTubeWatchWebView.swift",
        ]
    )
    func teardownsUseNativePauseBeforeBlankNavigation(path: String) throws {
        let source = try String(
            contentsOfFile: #filePath.replacingOccurrences(
                of: "Tests/KasetTests/WebPlaybackMediaPauseTests.swift",
                with: path
            ),
            encoding: .utf8
        )
        let teardownStart = try #require(source.range(of: "    func tearDown() {"))
        let teardownEnd = try #require(source.range(
            of: "self.webView = nil",
            range: teardownStart.upperBound ..< source.endIndex
        ))
        let teardown = source[teardownStart.lowerBound ..< teardownEnd.upperBound]
        let nativePause = try #require(teardown.range(of: "WebPlaybackMediaPause.tearDownPageMedia("))
        let blankLoad = try #require(teardown.range(of: "webView.load(URLRequest(url: blankURL))"))

        #expect(nativePause.lowerBound < blankLoad.lowerBound)
        #expect(!teardown.contains("querySelector('video')"))
    }

    @Test("A torn-down music WebView keeps its AirPlay retry cleanup")
    func musicTeardownKeepsAirPlayRetryCleanup() throws {
        let source = try String(
            contentsOfFile: #filePath.replacingOccurrences(
                of: "Tests/KasetTests/WebPlaybackMediaPauseTests.swift",
                with: "Sources/Kaset/Views/MiniPlayerWebView.swift"
            ),
            encoding: .utf8
        )

        #expect(source.contains("cleanupScript: \"window.__kasetAirPlayNavigationRetry?.cancel(); void 0;\""))
    }
}
