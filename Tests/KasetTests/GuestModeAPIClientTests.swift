import Foundation
import Testing
@testable import Kaset

@Suite(.serialized, .tags(.api))
struct GuestModeAPIClientTests {
    @Test("YouTube public requests omit auth headers when logged out")
    @MainActor
    func youTubePublicRequestsOmitAuthHeadersWhenLoggedOut() async throws {
        APICache.shared.invalidateAll()
        let authService = AuthService(webKitManager: MockWebKitManager())
        await authService.checkLoginStatus()

        let session = MockURLProtocol.makeMockSession()
        let apiRequestCount = Self.servePublicRequests(on: session, host: "www.youtube.com")
        defer { MockURLProtocol.reset(session: session) }

        let client = YouTubeClient(authService: authService, session: session)
        let response = try await client.search(query: "swift", filter: .all)

        #expect(response.videos.isEmpty)
        #expect(apiRequestCount.count == 1)
    }

    @Test("YouTube private requests fail before network when logged out")
    @MainActor
    func youTubePrivateRequestsFailBeforeNetworkWhenLoggedOut() async throws {
        let authService = AuthService(webKitManager: MockWebKitManager())
        await authService.checkLoginStatus()

        let session = MockURLProtocol.makeMockSession()
        let requestCount = Self.countRequests(on: session)
        defer { MockURLProtocol.reset(session: session) }

        let client = YouTubeClient(authService: authService, session: session)

        await #expect(throws: YTMusicError.self) {
            _ = try await client.getUserPlaylists()
        }
        #expect(requestCount.isEmpty)
    }

    @Test("YouTube Music public requests omit auth headers when logged out")
    @MainActor
    func youTubeMusicPublicRequestsOmitAuthHeadersWhenLoggedOut() async throws {
        APICache.shared.invalidateAll()
        let webKitManager = WebKitManager.makeTestInstance()
        let authService = AuthService(webKitManager: webKitManager)
        await authService.checkLoginStatus()

        let session = MockURLProtocol.makeMockSession()
        let apiRequestCount = Self.servePublicRequests(on: session, host: "music.youtube.com")
        defer { MockURLProtocol.reset(session: session) }

        let client = Self.musicClient(authService: authService, webKitManager: webKitManager, session: session)
        let response = try await client.search("swift", filter: .all)

        #expect(response.songs.isEmpty)
        #expect(apiRequestCount.count == 1)
    }

    @Test("YouTube Music private requests fail before network when logged out")
    @MainActor
    func youTubeMusicPrivateRequestsFailBeforeNetworkWhenLoggedOut() async throws {
        let webKitManager = WebKitManager.makeTestInstance()
        let authService = AuthService(webKitManager: webKitManager)
        await authService.checkLoginStatus()

        let session = MockURLProtocol.makeMockSession()
        let requestCount = Self.countRequests(on: session)
        defer { MockURLProtocol.reset(session: session) }

        let client = Self.musicClient(authService: authService, webKitManager: webKitManager, session: session)

        await #expect(throws: YTMusicError.self) {
            try await client.rateSong(videoId: "video", rating: .like)
        }
        #expect(requestCount.isEmpty)
    }

    @Test("YouTube public requests omit auth headers in logged-in guest mode")
    @MainActor
    func youTubePublicRequestsOmitAuthHeadersInLoggedInGuestMode() async throws {
        APICache.shared.invalidateAll()
        let authService = AuthService(webKitManager: MockWebKitManager())
        authService.completeLogin(sapisid: "test-sapisid")
        await authService.enterGuestMode()

        let session = MockURLProtocol.makeMockSession()
        let apiRequestCount = Self.servePublicRequests(on: session, host: "www.youtube.com")
        defer { MockURLProtocol.reset(session: session) }

        let client = YouTubeClient(authService: authService, session: session)
        let response = try await client.search(query: "swift", filter: .all)

        #expect(response.videos.isEmpty)
        #expect(apiRequestCount.count == 1)
    }

    @Test("YouTube private requests fail before network in logged-in guest mode")
    @MainActor
    func youTubePrivateRequestsFailBeforeNetworkInLoggedInGuestMode() async throws {
        let authService = AuthService(webKitManager: MockWebKitManager())
        authService.completeLogin(sapisid: "test-sapisid")
        await authService.enterGuestMode()

        let session = MockURLProtocol.makeMockSession()
        let requestCount = Self.countRequests(on: session)
        defer { MockURLProtocol.reset(session: session) }

        let client = YouTubeClient(authService: authService, session: session)

        await #expect(throws: YTMusicError.self) {
            _ = try await client.getUserPlaylists()
        }
        #expect(requestCount.isEmpty)
    }

    @Test("Account-list refresh can use the preserved session in guest mode")
    @MainActor
    func accountListRefreshUsesPreservedGuestSession() async throws {
        let webKitManager = WebKitManager.makeTestInstance()
        let authCookie = try #require(HTTPCookie(properties: [
            .name: "__Secure-3PAPISID",
            .value: "mock-token",
            .domain: ".youtube.com",
            .path: "/",
        ]))
        await webKitManager.dataStore.httpCookieStore.setCookie(authCookie)
        let authService = AuthService(webKitManager: webKitManager)
        authService.completeLogin(sapisid: "mock-token")
        await authService.enterGuestMode()

        let session = MockURLProtocol.makeMockSession()
        let accountRequestCount = LockedCounter()
        MockURLProtocol.setRequestHandler(for: session) { request in
            guard request.url?.path.contains("account/accounts_list") == true else {
                return try Self.response(
                    for: request,
                    contentType: "text/html",
                    body: Data(#"{"INNERTUBE_API_KEY":"mock-token"}"#.utf8)
                )
            }
            accountRequestCount.increment()
            #expect(request.value(forHTTPHeaderField: "Authorization") != nil)
            #expect(request.value(forHTTPHeaderField: "Cookie") != nil)
            #expect(request.httpShouldHandleCookies)
            return try Self.emptyJSONResponse(for: request)
        }
        defer { MockURLProtocol.reset(session: session) }

        let client = YTMusicClient(authService: authService, webKitManager: webKitManager, session: session)

        _ = try await client.fetchAccountsList(allowGuestMode: true)

        #expect(authService.isGuestModeEnabled)
        #expect(accountRequestCount.count == 1)
    }

    @Test("YouTube Music filtered search and continuation remain public in logged-in guest mode")
    @MainActor
    func youTubeMusicFilteredSearchRemainsPublicInLoggedInGuestMode() async throws {
        APICache.shared.invalidateAll()
        let webKitManager = WebKitManager.makeTestInstance()
        let authService = AuthService(webKitManager: webKitManager)
        authService.completeLogin(sapisid: "test-sapisid")
        await authService.enterGuestMode()

        let session = MockURLProtocol.makeMockSession()
        let apiRequestCount = Self.servePublicRequests(
            on: session,
            host: "music.youtube.com",
            path: "/youtubei/v1/search"
        )
        defer { MockURLProtocol.reset(session: session) }

        let client = Self.musicClient(authService: authService, webKitManager: webKitManager, session: session)

        _ = try await client.search("swift videos", filter: .videos)
        _ = try await client.search("swift profiles", filter: .profiles)
        _ = try await client.search("swift episodes", filter: .episodes)
        _ = try await client.getSearchContinuation(token: "guest-mode-search-continuation")

        #expect(apiRequestCount.count == 4)
    }

    @Test("YouTube Music public requests omit auth headers in logged-in guest mode")
    @MainActor
    func youTubeMusicPublicRequestsOmitAuthHeadersInLoggedInGuestMode() async throws {
        APICache.shared.invalidateAll()
        let webKitManager = WebKitManager.makeTestInstance()
        let authService = AuthService(webKitManager: webKitManager)
        authService.completeLogin(sapisid: "test-sapisid")
        await authService.enterGuestMode()

        let session = MockURLProtocol.makeMockSession()
        let apiRequestCount = Self.servePublicRequests(on: session, host: "music.youtube.com")
        defer { MockURLProtocol.reset(session: session) }

        let client = Self.musicClient(authService: authService, webKitManager: webKitManager, session: session)
        let response = try await client.search("swift", filter: .all)

        #expect(response.songs.isEmpty)
        #expect(apiRequestCount.count == 1)
    }

    private static func servePublicRequests(
        on session: URLSession,
        host: String,
        path: String? = nil
    ) -> LockedCounter {
        let requestCount = LockedCounter()
        MockURLProtocol.setRequestHandler(for: session) { request in
            requestCount.increment()
            #expect(request.url?.host == host)
            if let path {
                #expect(request.url?.path == path)
            }
            let authHeader = ["Author", "ization"].joined()
            let cookieHeader = ["Coo", "kie"].joined()
            #expect(request.value(forHTTPHeaderField: authHeader) == nil)
            #expect(request.value(forHTTPHeaderField: cookieHeader) == nil)
            #expect(request.httpShouldHandleCookies == false)
            return try Self.emptyJSONResponse(for: request)
        }
        return requestCount
    }

    private static func countRequests(on session: URLSession) -> LockedCounter {
        let requestCount = LockedCounter()
        MockURLProtocol.setRequestHandler(for: session) { request in
            requestCount.increment()
            return try Self.response(for: request, contentType: nil, body: Data(#"{}"#.utf8))
        }
        return requestCount
    }

    private static func emptyJSONResponse(for request: URLRequest) throws -> (HTTPURLResponse, Data) {
        try self.response(for: request, contentType: "application/json", body: JSON.object([:]).data())
    }

    private static func response(
        for request: URLRequest,
        contentType: String?,
        body: Data
    ) throws -> (HTTPURLResponse, Data) {
        let url = try #require(request.url)
        let response = try #require(HTTPURLResponse(
            url: url,
            statusCode: 200,
            httpVersion: nil,
            headerFields: contentType.map { ["Content-Type": $0] }
        ))
        return (response, body)
    }

    @MainActor
    private static func musicClient(
        authService: AuthService,
        webKitManager: WebKitManager,
        session: URLSession
    ) -> YTMusicClient {
        let resolver = YTMusicAPIKeyResolver(session: session, environment: { name in
            name == YTMusicAPIKeyResolver.environmentVariable ? "mock-token" : nil
        })
        return YTMusicClient(
            authService: authService,
            webKitManager: webKitManager,
            session: session,
            apiKeyResolver: resolver
        )
    }
}
