import Foundation
import Testing
@testable import Kaset

@Suite(.tags(.api))
@MainActor
struct YTMusicClientTests {
    private typealias Make = InnerTubeFixtures

    nonisolated static let searchPage: JSON = ["contents": ["tabbedSearchResultsRenderer": Make.sectionList([
        Make.shelf([], extra: ["continuations": [["nextContinuationData": ["continuation": "first-next"]]]]),
    ])]]

    nonisolated static let searchContinuation: JSON = ["onResponseReceivedActions": [["appendContinuationItemsAction": ["continuationItems": [
        Make.row("continued-video", "Continued Video", columns: [Make.runs("Video")], extra: [
            "navigationEndpoint": ["watchEndpoint": ["videoId": "continued-video", "watchEndpointMusicSupportedConfigs": [
                "watchEndpointMusicConfig": ["musicVideoType": "MUSIC_VIDEO_TYPE_UGC"],
            ]]],
        ]),
        Make.continuationItem("continuation-next"),
    ]]]]]

    private func error(_ operation: () async throws -> Void) async -> YTMusicError? {
        do {
            try await operation()
            return nil
        } catch {
            return error as? YTMusicError
        }
    }

    @Test
    func sapisidHashFormat() {
        let parts = InnerTubeSupport.sapisidHash(sapisid: "mock-token", origin: "https://music.youtube.com", timestamp: 1_703_001_600).split(separator: "_")
        #expect(parts.count == 2)
        #expect(parts.first == "1703001600")
        #expect(parts.last?.count == 40)
    }

    @Test(arguments: [("MPSPPLXz2p9abc123", "PLXz2p9abc123" as String?), ("MPSPP", nil), ("MPSPPX123", nil)])
    func podcastShowIdMapsToLikePlaylistId(showId: String, expected: String?) {
        #expect((try? PodcastShow.likePlaylistId(showId)) == expected)
    }

    @Test
    func searchSendsFilterParamsAndContinuationTokens() async throws {
        let server = InnerTubeServer { request in
            (200, request.body["continuation"].exists ? Self.searchContinuation : Self.searchPage)
        }
        let client = try await server.client()
        let videos = try await client.search("video query", filter: .videos)
        _ = try await client.search("profile query", filter: .profiles)
        _ = try await client.search("any query", filter: .all)
        let next = try await client.getSearchContinuation(token: #require(videos.continuationToken))

        #expect(videos.continuationToken == "first-next")
        #expect(next.videos.map(\.videoId) == ["continued-video"])
        #expect(next.continuationToken == "continuation-next")
        let requests = server.requests
        #expect(requests.map(\.endpoint) == Array(repeating: "search", count: 4))
        #expect(requests.map { $0.body["query"].string } == ["video query", "profile query", "any query", nil])
        #expect(requests.map { $0.body["params"].string } == [SearchFilter.videos.params, SearchFilter.profiles.params, nil, nil])
        #expect(requests.map { $0.body["continuation"].string } == [nil, nil, nil, "first-next"])
        #expect(SearchFilter.videos.params == "EgWKAQIQAWoMEA4QChADEAQQCRAF")
        #expect(SearchFilter.profiles.params == "EgWKAQJYAWoMEA4QChADEAQQCRAF")
    }

    @Test
    func feedSectionsAreCachedUntilForcedAndContinuationsBypassCache() async throws {
        let server = InnerTubeServer { _ in (200, [:]) }
        let client = try await server.client()
        _ = try await client.sections(.home, continuation: nil, forceRefresh: false)
        _ = try await client.sections(.home, continuation: nil, forceRefresh: false)
        _ = try await client.sections(.home, continuation: nil, forceRefresh: true)
        _ = try await client.sections(.home, continuation: "home-next", forceRefresh: false)
        #expect(server.requests.map { $0.body["browseId"].string } == ["FEmusic_home", "FEmusic_home", nil])
        #expect(server.requests.last?.body["continuation"].string == "home-next")
    }

    @Test
    func authenticatedRequestsCarrySAPISIDHash() async throws {
        let server = InnerTubeServer { _ in (200, [:]) }
        let client = try await server.client(authenticated: true)
        try await client.rateSong(videoId: "video", rating: .like)
        #expect(server.requests.first?.endpoint == "like/like")
        #expect(server.requests.first?.headers["Authorization"]?.hasPrefix("SAPISIDHASH ") == true)
    }

    @Test(arguments: [401, 403])
    func unauthorizedStatusThrowsAuthExpired(status: Int) async throws {
        let server = InnerTubeServer { _ in (status, [:]) }
        let client = try await server.client(authenticated: true)
        guard case .authExpired = await self.error({ try await client.rateSong(videoId: "video", rating: .like) }) else {
            Issue.record("Expected authExpired")
            return
        }
    }

    @Test
    func signedOutClientRejectsAuthEndpointsWithoutNetwork() async throws {
        let server = InnerTubeServer { _ in (200, [:]) }
        let client = try await server.client()
        guard case .notAuthenticated = await self.error({ try await client.subscribeToPodcast(showId: "MPSPPLabc") }) else {
            Issue.record("Expected notAuthenticated")
            return
        }
        guard case .invalidInput = await self.error({ try await client.subscribeToPodcast(showId: "MPSPPX123") }) else {
            Issue.record("Expected invalidInput")
            return
        }
        #expect(server.requests.isEmpty)
    }
}
