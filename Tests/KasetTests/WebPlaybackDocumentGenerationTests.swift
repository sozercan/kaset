import Foundation
import Testing
@testable import Kaset

@Suite("Web playback document generation")
struct WebPlaybackDocumentGenerationTests {
    @Test("JavaScript string literals escape untrusted video identifiers")
    func javascriptLiteralEscaping() {
        let literal = WebPlaybackDocumentGeneration.javaScriptStringLiteral("x';alert(1)//")

        #expect(literal.hasPrefix("\""))
        #expect(literal.hasSuffix("\""))
        #expect(!literal.hasPrefix("'"))
        #expect(WebPlaybackDocumentGeneration.javaScriptStringLiteral(nil) == "null")
    }

    @Test("Suppression script keeps an invalidated document from restarting media")
    func mediaSuppressionScriptIsPersistent() {
        let script = WebPlaybackDocumentGeneration.mediaSuppressionScript

        #expect(script.contains("window.__kasetPlaybackSuppressed = true"))
        #expect(script.contains("document.addEventListener('play'"))
        #expect(script.contains("}, true);"))
        #expect(script.contains("media.pause()"))
    }

    @Test("Retryable WebKit cancellation errors do not terminally fail navigation")
    func retryableCancellationClassification() {
        let cancelled = NSError(
            domain: NSURLErrorDomain,
            code: URLError.cancelled.rawValue
        )
        let policyChange = NSError(domain: "WebKitErrorDomain", code: 102)
        let offline = NSError(domain: NSURLErrorDomain, code: URLError.notConnectedToInternet.rawValue)

        #expect(WebPlaybackNavigationFailure.isRetryableCancellation(cancelled))
        #expect(WebPlaybackNavigationFailure.isRetryableCancellation(policyChange))
        #expect(!WebPlaybackNavigationFailure.isRetryableCancellation(offline))
    }

    @Test("Malformed or unrelated URL query values do not decode a document generation")
    func malformedURLQueryValuesDoNotDecode() throws {
        let unrelated = try #require(URL(string: "https://example.test/watch?other=42"))
        let malformed = try #require(URL(string: "https://example.test/watch?kasetDocumentGeneration=nope"))

        #expect(WebPlaybackDocumentGeneration.generation(from: unrelated) == nil)
        #expect(WebPlaybackDocumentGeneration.generation(from: malformed) == nil)
        #expect(WebPlaybackDocumentGeneration.generation(from: nil) == nil)
        let fragment = try #require(URL(
            string: "https://example.test/watch#kasetDocumentGeneration=42"
        ))
        #expect(WebPlaybackDocumentGeneration.generation(from: fragment) == 42)
    }

    @Test("Playback navigation only trusts the expected HTTPS origin")
    func playbackNavigationRequiresExpectedOrigin() throws {
        let expected = try #require(URL(string: "https://music.youtube.com/watch?v=video"))
        let wrongHost = try #require(URL(string: "https://consent.youtube.com/continue"))
        let wrongScheme = try #require(URL(string: "http://music.youtube.com/watch?v=video"))

        #expect(WebPlaybackDocumentGeneration.isExpectedPlaybackURL(
            expected,
            host: "music.youtube.com"
        ))
        #expect(!WebPlaybackDocumentGeneration.isExpectedPlaybackURL(
            wrongHost,
            host: "music.youtube.com"
        ))
        #expect(!WebPlaybackDocumentGeneration.isExpectedPlaybackURL(
            wrongScheme,
            host: "music.youtube.com"
        ))
        #expect(!WebPlaybackDocumentGeneration.isExpectedPlaybackURL(
            nil,
            host: "music.youtube.com"
        ))
    }

    @Test("Fragment-only navigation is distinguished from a document-changing URL")
    func fragmentOnlyNavigationDetection() throws {
        let current = try #require(URL(string: "https://example.test/watch?v=video#one"))
        let fragmentChange = try #require(URL(string: "https://example.test/watch?v=video#two"))
        let queryChange = try #require(URL(string: "https://example.test/watch?v=other#two"))

        #expect(WebPlaybackDocumentGeneration.isFragmentOnlyNavigation(
            from: current,
            to: fragmentChange
        ))
        #expect(!WebPlaybackDocumentGeneration.isFragmentOnlyNavigation(
            from: current,
            to: queryChange
        ))
        #expect(!WebPlaybackDocumentGeneration.isFragmentOnlyNavigation(
            from: current,
            to: current
        ))
    }

    @Test("Internal blank navigations are recognized")
    func internalBlankNavigationDetection() throws {
        #expect(WebPlaybackDocumentGeneration.isInternalBlankNavigation(nil))
        #expect(try WebPlaybackDocumentGeneration.isInternalBlankNavigation(
            #require(URL(string: "about:blank"))
        ))
        #expect(try WebPlaybackDocumentGeneration.isInternalBlankNavigation(
            #require(URL(string: "data:text/html,"))
        ))
        #expect(try !WebPlaybackDocumentGeneration.isInternalBlankNavigation(
            #require(URL(string: "https://example.test"))
        ))
    }

    @Test("Internal blank responses need explicit allowance and insecure origins are rejected")
    func internalBlankAndInsecureResponses() throws {
        let blank = try Self.plainResponse("about:blank#kasetBlankGeneration=7")
        let encodedBlank = try Self.plainResponse("about:blank%23kasetBlankGeneration=7")
        let data = try Self.plainResponse("data:text/html,")
        let insecure = try Self.response(#require(URL(string: "http://music.youtube.com/watch?v=video")), status: 200)

        for response in [blank, encodedBlank, data] {
            #expect(!Self.acceptsPlayback(response))
            #expect(Self.acceptsPlayback(response, allowsInternalBlank: true))
        }
        #expect(!Self.acceptsPlayback(insecure))
        #expect(!Self.acceptsPlayback(insecure, allowsInternalBlank: true))
    }

    @Test("Playback response requires 2xx status and the expected watch identity")
    func playbackResponseRequiresSuccessAndExpectedIdentity() throws {
        let generation = 42
        let expectedURL = try #require(URL(
            string: "https://music.youtube.com/watch?v=video&kasetDocumentGeneration=\(generation)"
        ))
        let wrongVideoURL = try #require(URL(
            string: "https://music.youtube.com/watch?v=other&kasetDocumentGeneration=\(generation)"
        ))
        let consentURL = try #require(URL(string: "https://consent.youtube.com/m"))

        let success = try Self.response(expectedURL, status: 200)
        let serverError = try Self.response(expectedURL, status: 503)
        let wrongVideo = try Self.response(wrongVideoURL, status: 200)
        let consent = try Self.response(consentURL, status: 200)

        #expect(Self.acceptsPlayback(success))
        #expect(!Self.acceptsPlayback(serverError))
        #expect(!Self.acceptsPlayback(wrongVideo))
        #expect(Self.acceptsPlayback(consent))
    }

    private static func response(_ url: URL, status: Int) throws -> HTTPURLResponse {
        try #require(HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil))
    }

    private static func plainResponse(_ string: String) throws -> URLResponse {
        try URLResponse(url: #require(URL(string: string)), mimeType: nil, expectedContentLength: 0, textEncodingName: nil)
    }

    private static func acceptsPlayback(_ response: URLResponse, allowsInternalBlank: Bool = false) -> Bool {
        WebPlaybackDocumentGeneration.acceptsMainFrameResponse(
            response,
            expectedHost: "music.youtube.com",
            expectedVideoID: "video",
            allowsInternalBlank: allowsInternalBlank
        )
    }
}
