import Foundation
import Testing
@testable import Kaset

@Suite(.tags(.api), .timeLimit(.minutes(1)))
@MainActor
struct PlaylistContinuationCacheTests {
    nonisolated static let page: JSON = ["onResponseReceivedActions": [["appendContinuationItemsAction": ["continuationItems": [
        InnerTubeFixtures.row("song", "Title"),
        InnerTubeFixtures.continuationItem("next"),
    ]]]]]

    @Test
    func queueRetryReloadsBothCachedPagesAfterRepeatedCursor() async throws {
        let pages = LockedCounter()
        let server = InnerTubeServer { request in
            if request.body["continuation"].string == nil {
                let items = [InnerTubeFixtures.row("first", "First"), InnerTubeFixtures.continuationItem("next")]
                return (200, InnerTubeFixtures.browsePage(sections: [InnerTubeFixtures.shelf(items, key: "musicPlaylistShelfRenderer")]))
            }
            if pages.increment() == 1 { return (200, Self.page) }
            return (200, ["onResponseReceivedActions": [["appendContinuationItemsAction": ["continuationItems": [
                InnerTubeFixtures.row("song", "Title"), InnerTubeFixtures.row("last", "Last"),
            ]]]]])
        }
        let client = try await server.client()
        let model = PlaylistDetailViewModel(playlist: TestFixtures.makePlaylist(id: "VLPL-cache"), client: client)
        let harness = PlayerHarness()
        defer { harness.tearDown() }
        await model.load()
        await PlaylistPlaybackActions.shuffleLoadedPlaylist(model, playerService: harness.player) { $0.tracks }.value
        try #require(harness.player.queueLoader.canRetry)
        #expect(server.requests.count == 2)
        await harness.player.queueLoader.retryLoading()
        #expect(server.requests.count == 4)
        #expect(harness.player.queue.map(\.videoId) == ["first", "song", "last"])
        #expect(!harness.player.queueLoader.canRetry)
    }

    @Test
    func playlistPagesCacheOnlyParsedResultsAndStaySeparateFromRawBrowse() async throws {
        let server = InnerTubeServer { _ in (200, Self.page) }
        let client = try await server.client()
        for _ in 0 ..< 2 {
            let page = try await client.getPlaylistContinuation(token: "page")
            #expect(page.tracks.map(\.videoId) == ["song"])
            #expect(page.continuationToken == "next")
        }
        #expect(server.requests.count == 1)
        let request = try #require(server.requests.first)
        #expect(request.endpoint == "browse")
        #expect(request.body["continuation"] == "page")
        #expect(request.body["context", "client", "clientName"] == "WEB_REMIX")
        let key = try #require(APICache.key(endpoint: "browse", body: request.body, scope: "guest"))
        let cache = client.transport.cache
        #expect(cache.count == 1)
        #expect(cache.get(key, as: JSON.self) == nil)
        let parsed = cache.get("\(key):\(String(reflecting: PlaylistContinuationResponse.self))", as: PlaylistContinuationResponse.self)
        #expect(parsed?.continuationToken == "next")

        for _ in 0 ..< 2 {
            _ = try await client.sections(.home, continuation: "page", forceRefresh: false)
            _ = try await client.getPlaylistContinuation(token: "page")
        }
        #expect(server.requests.count == 2)
        #expect(cache.get(key, as: JSON.self) == Self.page)
        let error = await #expect(throws: YTMusicError.self) { try await client.getPlaylistContinuation(token: "page", requiresAuth: true) }
        guard case .notAuthenticated = error else {
            Issue.record("Expected a signed-out request to fail before cache lookup")
            return
        }
        #expect(server.requests.count == 2)
    }

    @Test
    func playlistPagesRespectAccountScopeAndMutations() async throws {
        let server = InnerTubeServer { _ in (200, Self.page) }
        let client = try await server.client(authenticated: true)
        for scope in ["primary", "other", "primary"] {
            client.accountScopeProvider = { scope }
            _ = try await client.getPlaylistContinuation(token: "page", requiresAuth: true)
        }
        #expect(server.requests.count == 2)
        try await client.rateSong(videoId: "song", rating: .like)
        _ = try await client.getPlaylistContinuation(token: "page", requiresAuth: true)
        #expect(server.requests.map(\.endpoint) == ["browse", "browse", "like/like", "browse"])
    }

    @Test
    func invalidationRejectsAnInFlightPlaylistPage() async throws {
        let server = InnerTubeServer { _ in (200, Self.page) }
        let client = try await server.client()
        MockURLProtocol.holdResponses(for: server.session, untilRequests: 2)
        let pending = Task { try await client.getPlaylistContinuation(token: "page") }
        defer { pending.cancel() }
        while await server.session.allTasks.isEmpty {
            try await Task.sleep(for: .milliseconds(5))
        }
        client.transport.cache.invalidateMutationCaches()
        MockURLProtocol.holdResponses(for: server.session, untilRequests: 0)
        let result = try await pending.value
        #expect(result.continuationToken == "next")
        _ = try await client.getPlaylistContinuation(token: "page")
        #expect(server.requests.count == 2)
    }

    @Test
    func cancelledAndFailedRequestsLeaveNoCachedPage() async throws {
        let attempts = LockedCounter()
        let server = InnerTubeServer { _ in
            switch attempts.increment() {
            case 1: throw MockURLProtocol.NoResponse()
            case 2: (400, [:])
            default: (200, Self.page)
            }
        }
        let client = try await server.client()
        let pending = Task { try await client.getPlaylistContinuation(token: "page") }
        defer { pending.cancel() }
        try #require(await eventually { attempts.count == 1 })
        pending.cancel()
        await #expect(throws: CancellationError.self) { try await pending.value }
        let error = await #expect(throws: YTMusicError.self) { try await client.getPlaylistContinuation(token: "page") }
        guard case .apiError(_, code: 400) = error else {
            Issue.record("Expected the original HTTP error")
            return
        }
        let page = try await client.getPlaylistContinuation(token: "page")
        #expect(page.continuationToken == "next")
        #expect(server.requests.count == 3)
    }
}
