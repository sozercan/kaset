import Foundation
import Synchronization
import Testing
@testable import Kaset

@Suite(.tags(.api))
@MainActor
struct YTMusicAPIKeyResolverTests {
    private final class Recorder: Sendable {
        let requests = Mutex<[URLRequest]>([])
    }

    private func resolver(status: Int = 200, html: String, recorder: Recorder = Recorder()) -> (YTMusicAPIKeyResolver, URLSession) {
        let session = MockURLProtocol.makeMockSession { request in
            recorder.requests.withLock { $0.append(request) }
            let url = try #require(request.url)
            return try (#require(HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)), Data(html.utf8))
        }
        return (YTMusicAPIKeyResolver(session: session) { _ in nil }, session)
    }

    @Test
    func environmentOverrideIsTrimmedAndSkipsNetwork() async throws {
        let session = MockURLProtocol.makeMockSession { _ in throw URLError(.badServerResponse) }
        defer { MockURLProtocol.reset(session: session) }
        let resolver = YTMusicAPIKeyResolver(session: session) { $0 == YTMusicAPIKeyResolver.environmentVariable ? "  mock-token\n" : nil }
        #expect(try await resolver.resolve() == "mock-token")
    }

    @Test
    func concurrentResolvesShareOneCookielessFetch() async throws {
        let recorder = Recorder()
        let (resolver, session) = self.resolver(html: #"ytcfg.set({"INNERTUBE_API_KEY":"mock-token","INNERTUBE_API_VERSION":"v1"});"#, recorder: recorder)
        defer { MockURLProtocol.reset(session: session) }
        async let first = resolver.resolve()
        async let second = resolver.resolve()
        #expect(try await [first, second, resolver.resolve()] == ["mock-token", "mock-token", "mock-token"])
        let requests = recorder.requests.withLock { $0 }
        #expect(requests.count == 1)
        #expect(requests.first?.httpShouldHandleCookies == false)
        #expect(requests.first?.value(forHTTPHeaderField: "Cookie") == "SOCS=CAI")
        #expect(requests.first?.value(forHTTPHeaderField: "User-Agent") == APISessionConfiguration.userAgent)
    }

    @Test
    func httpFailureMapsToAPIError() async {
        let (resolver, session) = self.resolver(status: 503, html: "temporarily unavailable")
        defer { MockURLProtocol.reset(session: session) }
        let error = await #expect(throws: YTMusicError.self) { try await resolver.resolve() }
        guard case let .apiError(_, code) = error else {
            Issue.record("Expected apiError")
            return
        }
        #expect(code == 503)
    }

    @Test
    func missingKeyMapsToParseError() async {
        let (resolver, session) = self.resolver(html: "<html></html>")
        defer { MockURLProtocol.reset(session: session) }
        let error = await #expect(throws: YTMusicError.self) { try await resolver.resolve() }
        guard case .parseError = error else {
            Issue.record("Expected parseError")
            return
        }
    }
}
