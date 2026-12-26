import Foundation
import Synchronization
import Testing
@testable import Kaset

struct InnerTubeRequest: Sendable {
    let endpoint: String
    let body: JSON
    let headers: [String: String]
    let query: [String: String]
}

final class InnerTubeServer: Sendable {
    typealias Handler = @Sendable (InnerTubeRequest) throws -> (Int, JSON)

    let session = MockURLProtocol.makeMockSession()
    private let recorded = Mutex<[InnerTubeRequest]>([])

    var requests: [InnerTubeRequest] {
        self.recorded.withLock { $0 }
    }

    init(_ handler: @escaping Handler) {
        MockURLProtocol.setRequestHandler(for: self.session) { [weak self] request in
            let url = try #require(request.url)
            let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            let recorded = try InnerTubeRequest(
                endpoint: url.path.replacingOccurrences(of: "/youtubei/v1/", with: ""),
                body: request.httpMethod == "GET" ? .null : JSON(data: Self.body(request)),
                headers: request.allHTTPHeaderFields ?? [:],
                query: Dictionary(query.map { ($0.name, $0.value ?? "") }) { $1 }
            )
            self?.recorded.withLock { $0.append(recorded) }
            let (status, json) = try handler(recorded)
            let response = try #require(HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil))
            return try (response, json.data())
        }
    }

    deinit {
        MockURLProtocol.reset(session: self.session)
    }

    @MainActor
    func client(authenticated: Bool = false, identity: BrowserIdentity = .reported) async throws -> YTMusicClient {
        try await Self.client(session: self.session, authenticated: authenticated, identity: identity)
    }

    @MainActor
    static func client(session: URLSession, authenticated: Bool, identity: BrowserIdentity = .reported) async throws -> YTMusicClient {
        let webKitManager = WebKitManager.makeTestInstance()
        let authService = AuthService(webKitManager: webKitManager)
        if authenticated {
            let properties: [HTTPCookiePropertyKey: Any] = [.name: "SAPISID", .value: "test-cookie", .domain: ".youtube.com", .path: "/"]
            try await webKitManager.dataStore.httpCookieStore.setCookie(#require(HTTPCookie(properties: properties)))
            authService.signIn(sapisid: "test-cookie", identity: identity)
        }
        let resolver = YTMusicAPIKeyResolver(session: session) { $0 == YTMusicAPIKeyResolver.environmentVariable ? "mock-token" : nil }
        return YTMusicClient(authService: authService, webKitManager: webKitManager, session: session, apiKeyResolver: resolver, cache: APICache())
    }

    static func body(_ request: URLRequest) throws -> Data {
        if let body = request.httpBody {
            return body
        }
        let stream = try #require(request.httpBodyStream)
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            guard count > 0 else { break }
            data.append(buffer, count: count)
        }
        return data
    }
}
