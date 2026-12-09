import Foundation
import Testing
@testable import Kaset

@Suite(.serialized, .tags(.api), .timeLimit(.minutes(1)))
@MainActor
struct HomeRefreshCacheTests {
    @Test("YouTube force refresh bypasses and replaces the Home cache")
    func youtubeHomeForceRefreshReplacesCache() async throws {
        let session = MockURLProtocol.makeMockSession()
        let requestCount = LockedCounter()
        MockURLProtocol.setRequestHandler(for: session) { request in
            let ordinal = requestCount.increment()
            let payload = Self.youtubeHomePayload(title: "Shelf \(ordinal)")
            return try Self.response(for: request, payload: payload)
        }
        defer { MockURLProtocol.reset(session: session) }

        let webKitManager = WebKitManager.makeTestInstance()
        let authService = AuthService(webKitManager: webKitManager)
        await authService.checkLoginStatus()
        let client = YouTubeClient(
            authService: authService,
            webKitManager: webKitManager,
            session: session,
            cache: APICache()
        )

        let initial = try await client.getHomeBundle(forceRefresh: false)
        let cached = try await client.getHomeBundle(forceRefresh: false)
        let refreshed = try await client.getHomeBundle(forceRefresh: true)
        let refreshedCache = try await client.getHomeBundle(forceRefresh: false)

        #expect(initial.shelves.first?.title == "Shelf 1")
        #expect(cached.shelves.first?.title == "Shelf 1")
        #expect(refreshed.shelves.first?.title == "Shelf 2")
        #expect(refreshedCache.shelves.first?.title == "Shelf 2")
        #expect(requestCount.count == 2)
    }

    @Test("A stale YouTube continuation cannot replace a forced refresh continuation")
    func youtubeHomeForceRefreshFencesInFlightContinuation() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [HomeRefreshControlledURLProtocol.self]
        let session = URLSession(configuration: configuration)
        HomeRefreshControlledURLProtocol.reset()
        defer {
            session.invalidateAndCancel()
            HomeRefreshControlledURLProtocol.reset()
        }

        let webKitManager = WebKitManager.makeTestInstance()
        let authService = AuthService(webKitManager: webKitManager)
        await authService.checkLoginStatus()
        let client = YouTubeClient(
            authService: authService,
            webKitManager: webKitManager,
            session: session,
            cache: APICache()
        )

        let seedTask = Task {
            try await client.getHomeBundle(forceRefresh: false)
        }
        let seedRequest = await HomeRefreshControlledURLProtocol.nextRequest()
        try HomeRefreshControlledURLProtocol.respond(
            seedRequest,
            data: JSONSerialization.data(
                withJSONObject: Self.youtubeHomePayload(title: "Seed", continuation: "old-page")
            )
        )
        _ = try await seedTask.value

        let staleContinuationTask = Task {
            try await client.getHomeFeedContinuation()
        }
        let staleContinuationRequest = await HomeRefreshControlledURLProtocol.nextRequest()

        let freshTask = Task {
            try await client.getHomeBundle(forceRefresh: true)
        }
        let freshRequest = await HomeRefreshControlledURLProtocol.nextRequest()
        try HomeRefreshControlledURLProtocol.respond(
            freshRequest,
            data: JSONSerialization.data(
                withJSONObject: Self.youtubeHomePayload(title: "Fresh", continuation: "fresh-page")
            )
        )
        _ = try await freshTask.value

        try HomeRefreshControlledURLProtocol.respond(
            staleContinuationRequest,
            data: Self.youtubeHomeContinuationPayload(continuation: "stale-next-page")
        )
        let staleFeed = try await staleContinuationTask.value
        #expect(staleFeed == nil)

        let continuationTask = Task {
            try await client.getHomeFeedContinuation()
        }
        let continuationRequest = await HomeRefreshControlledURLProtocol.nextRequest()
        let continuationBody = try Self.requestBody(from: continuationRequest.request)
        #expect(continuationBody["continuation"] as? String == "fresh-page")

        try HomeRefreshControlledURLProtocol.respond(
            continuationRequest,
            data: Self.youtubeHomeContinuationPayload()
        )
        _ = try await continuationTask.value
        #expect(HomeRefreshControlledURLProtocol.requestCount == 4)
    }

    @Test("YouTube refresh keeps deferred topic rails cache-bypassed")
    func youtubeRefreshForcesDeferredTopicRails() async {
        let client = MockYouTubeClient()
        let viewModel = YouTubeHomeViewModel(client: client)
        client.homeFeed = YouTubeFeed(
            videos: MockYouTubeClient.makeVideos(count: 3),
            continuation: nil
        )
        client.homeChips = (0 ..< 4).map { index in
            YouTubeHomeChip(title: "Topic \(index)", continuation: "tok-\(index)")
        }
        client.homeTopicFeeds = Dictionary(uniqueKeysWithValues: (0 ..< 4).map { index in
            ("tok-\(index)", YouTubeFeed(videos: MockYouTubeClient.makeVideos(count: 2), continuation: nil))
        })

        await viewModel.load()
        await viewModel.refresh()

        #expect(client.requestedTopicForceRefreshes == [false, false, true, true])
        #expect(viewModel.hasMoreTopicRails)

        await viewModel.loadMoreTopicRails()

        #expect(client.requestedTopicForceRefreshes == [false, false, true, true, true, true])
        #expect(viewModel.hasMoreTopicRails == false)
    }

    @Test("A stale YouTube topic response cannot overwrite a forced refresh")
    func youtubeTopicForceRefreshFencesStaleCacheWrite() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [HomeRefreshControlledURLProtocol.self]
        let session = URLSession(configuration: configuration)
        HomeRefreshControlledURLProtocol.reset()
        defer {
            session.invalidateAndCancel()
            HomeRefreshControlledURLProtocol.reset()
        }

        let webKitManager = WebKitManager.makeTestInstance()
        let authService = AuthService(webKitManager: webKitManager)
        await authService.checkLoginStatus()
        let client = YouTubeClient(
            authService: authService,
            webKitManager: webKitManager,
            session: session,
            cache: APICache()
        )

        let staleTask = Task {
            try await client.getHomeTopicFeed(continuation: "topic", forceRefresh: false)
        }
        let staleRequest = await HomeRefreshControlledURLProtocol.nextRequest()

        let freshTask = Task {
            try await client.getHomeTopicFeed(continuation: "topic", forceRefresh: true)
        }
        let freshRequest = await HomeRefreshControlledURLProtocol.nextRequest()

        try HomeRefreshControlledURLProtocol.respond(
            freshRequest,
            data: Self.youtubeTopicPayload(videoID: "fresh")
        )
        let refreshed = try await freshTask.value

        try HomeRefreshControlledURLProtocol.respond(
            staleRequest,
            data: Self.youtubeTopicPayload(videoID: "stale")
        )
        _ = try await staleTask.value

        try HomeRefreshControlledURLProtocol.setAutomaticResponse(
            Self.youtubeTopicPayload(videoID: "unexpected-network-request")
        )
        let cached = try await client.getHomeTopicFeed(continuation: "topic", forceRefresh: false)

        #expect(refreshed.videos.first?.videoId == "fresh")
        #expect(cached.videos.first?.videoId == "fresh")
        #expect(HomeRefreshControlledURLProtocol.requestCount == 2)
    }

    nonisolated static func response(
        for request: URLRequest,
        payload: Any
    ) throws -> (HTTPURLResponse, Data) {
        let url = try #require(request.url)
        let data = try JSONSerialization.data(withJSONObject: payload)
        let response = try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
        return (response, data)
    }

    nonisolated static func requestBody(from request: URLRequest) throws -> [String: Any] {
        let data = try InnerTubeServer.body(request)
        return try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    nonisolated static func youtubeHomePayload(title: String, continuation: String? = nil) -> Any {
        let video: JSON = ["richItemRenderer": ["content": ["videoRenderer": ["videoId": "video", "title": InnerTubeFixtures.runs("Video")]]]]
        let shelf: JSON = ["richSectionRenderer": ["content": ["richShelfRenderer": ["title": InnerTubeFixtures.runs(title), "contents": [video]]]]]
        let contents = [shelf] + (continuation.map { [InnerTubeFixtures.continuationItem($0)] } ?? [])
        let grid: JSON = ["richGridRenderer": ["contents": .array(contents)]]
        return JSON.object(["contents": ["twoColumnBrowseResultsRenderer": ["tabs": [["tabRenderer": ["content": grid]]]]]]).any
    }

    nonisolated static func youtubeHomeContinuationPayload(continuation: String? = nil) throws -> Data {
        try self.appendPayload(continuation.map { [InnerTubeFixtures.continuationItem($0)] } ?? [])
    }

    nonisolated static func youtubeTopicPayload(videoID: String) throws -> Data {
        let renderer: JSON = ["videoRenderer": ["videoId": .string(videoID), "title": InnerTubeFixtures.runs("Video \(videoID)")]]
        return try Self.appendPayload([["richItemRenderer": ["content": renderer]]])
    }

    nonisolated static func appendPayload(_ items: [JSON]) throws -> Data {
        try JSON.object(["onResponseReceivedActions": [["appendContinuationItemsAction": ["continuationItems": .array(items)]]]]).data()
    }
}

private final class HomeRefreshControlledURLProtocol: URLProtocol {
    private static let lock = NSLock()
    // swiftlint:disable:next modifier_order
    private nonisolated(unsafe) static var pendingRequests: [HomeRefreshControlledURLProtocol] = []
    // swiftlint:disable:next modifier_order
    private nonisolated(unsafe) static var automaticResponse: Data?
    // swiftlint:disable:next modifier_order
    private nonisolated(unsafe) static var observedRequestCount = 0

    static var requestCount: Int {
        lock.withLock { Self.observedRequestCount }
    }

    override static func canInit(with _: URLRequest) -> Bool {
        true
    }

    override static func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        let automaticResponse: Data? = Self.lock.withLock {
            Self.observedRequestCount += 1
            if let automaticResponse = Self.automaticResponse {
                return automaticResponse
            }
            Self.pendingRequests.append(self)
            return nil
        }

        if let automaticResponse {
            Self.respond(self, data: automaticResponse)
        }
    }

    override func stopLoading() {}

    @MainActor
    static func nextRequest() async -> HomeRefreshControlledURLProtocol {
        while true {
            let request: HomeRefreshControlledURLProtocol? = Self.lock.withLock {
                if !Self.pendingRequests.isEmpty {
                    return Self.pendingRequests.removeFirst()
                }
                return nil
            }
            if let request {
                return request
            }
            await Task.yield()
        }
    }

    static func setAutomaticResponse(_ data: Data) {
        self.lock.withLock {
            Self.automaticResponse = data
        }
    }

    static func reset() {
        self.lock.withLock {
            Self.pendingRequests = []
            Self.automaticResponse = nil
            Self.observedRequestCount = 0
        }
    }

    static func respond(_ protocolInstance: HomeRefreshControlledURLProtocol, data: Data) {
        guard let url = protocolInstance.request.url,
              let response = HTTPURLResponse(
                  url: url,
                  statusCode: 200,
                  httpVersion: nil,
                  headerFields: ["Content-Type": "application/json"]
              )
        else {
            protocolInstance.client?.urlProtocol(
                protocolInstance,
                didFailWithError: URLError(.badServerResponse)
            )
            return
        }

        protocolInstance.client?.urlProtocol(
            protocolInstance,
            didReceive: response,
            cacheStoragePolicy: .notAllowed
        )
        protocolInstance.client?.urlProtocol(protocolInstance, didLoad: data)
        protocolInstance.client?.urlProtocolDidFinishLoading(protocolInstance)
    }
}
