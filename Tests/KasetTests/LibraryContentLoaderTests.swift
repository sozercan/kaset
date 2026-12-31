import Foundation
import Testing
@testable import Kaset

@Suite(.tags(.api), .timeLimit(.minutes(1)))
@MainActor
struct LibraryContentLoaderTests {
    private typealias Make = InnerTubeFixtures

    nonisolated static func album(_ id: String, title: String? = nil) -> JSON {
        let endpoint: JSON = ["browseEndpoint": ["browseId": .string(id), "browseEndpointContextSupportedConfigs": [
            "browseEndpointContextMusicConfig": ["pageType": "MUSIC_PAGE_TYPE_ALBUM"],
        ]]]
        return ["musicTwoRowItemRenderer": ["title": Make.runs(title ?? id), "subtitle": Make.runs("Album", " • ", "Artist"), "navigationEndpoint": endpoint]]
    }

    nonisolated static func grid(_ ids: [String], next: String?, key: String = "gridRenderer") -> JSON {
        let continuations: JSON = next.map { [["nextContinuationData": ["continuation": .string($0)]]] } ?? .null
        return .object([key: ["items": .array(ids.map { Self.album($0) }), "continuations": continuations]])
    }

    nonisolated static func page(_ ids: [String], next: String? = nil) -> JSON {
        Make.browsePage(sections: [self.grid(ids, next: next)])
    }

    nonisolated static func continuation(_ ids: [String], next: String?) -> JSON {
        ["continuationContents": self.grid(ids, next: next, key: "gridContinuation")]
    }

    nonisolated static let emptyTrustedPage: JSON = .object(Make.browsePage(sections: [Make.shelf([])]).object.merging([
        "responseContext": ["serviceTrackingParams": [["params": [
            ["key": "logged_in", "value": "1"], ["key": "browse_id", "value": "FEmusic_liked_albums"],
        ]]]],
    ]) { $1 })

    private func load(albums: [String: (Int, JSON)]) async throws -> (LibraryContentParser.LibraryContent, InnerTubeServer) {
        let server = InnerTubeServer { request in
            if request.body["browseId"].string == "FEmusic_library_landing" {
                return (200, Self.page(["MPRELANDING"]))
            }
            let key = request.body["continuation"].string ?? request.body["browseId"].string ?? ""
            return albums[key] ?? (200, [:])
        }
        return try await (server.client(authenticated: true).getLibraryContent(), server)
    }

    @Test
    func followsAlbumPagesAndStopsOnRepeatedToken() async throws {
        let (content, server) = try await self.load(albums: [
            "FEmusic_liked_albums": (200, Self.page(["MPREA"], next: "page-2")),
            "page-2": (200, Self.continuation(["MPREB"], next: "page-3")),
            "page-3": (200, Self.continuation(["MPREC"], next: "page-2")),
        ])
        #expect(content.albums.map(\.id) == ["MPREA", "MPREB", "MPREC", "MPRELANDING"])
        #expect(content.albumsSource == .partial)
        #expect(server.requests.compactMap { $0.body["continuation"].string } == ["page-2", "page-3"])
        #expect(Set(server.requests.compactMap { $0.body["browseId"].string }) == [
            "FEmusic_library_landing", "FEmusic_liked_playlists", "FEmusic_liked_albums", "FEmusic_library_corpus_artists", Playlist.uploadedSongsBrowseID,
        ])
    }

    @Test
    func albumPagesKeepFirstOccurrenceAndOrder() async throws {
        let lastPage: JSON = ["continuationContents": ["gridContinuation": ["items": [
            Self.album("MPREA", title: "Later A"),
            Self.album("MPREC", title: "First C"),
            Self.album("MPREC", title: "Later C"),
            Self.album("MPREB", title: "Later B"),
        ]]]]
        let (content, _) = try await self.load(albums: [
            "FEmusic_liked_albums": (200, Self.page(["MPREB", "MPREB"], next: "page-2")),
            "page-2": (200, Self.continuation(["MPREA", "MPREB"], next: "page-3")),
            "page-3": (200, lastPage),
        ])
        #expect(content.albums.map(\.id) == ["MPREB", "MPREA", "MPREC"])
        #expect(content.albums.map(\.title) == ["MPREB", "MPREA", "First C"])
        #expect(content.albumsSource == .dedicated)
    }

    @Test
    func completeDedicatedAlbumsExcludeLandingPreview() async throws {
        let (content, _) = try await self.load(albums: ["FEmusic_liked_albums": (200, Self.page(["MPREA"]))])
        #expect(content.albums.map(\.id) == ["MPREA"])
        #expect(content.albumsSource == .dedicated)
        #expect(content.artistsSource == .landingFallback)
    }

    @Test
    func recognizedEmptySavedAlbumsAreAuthoritative() async throws {
        let (content, _) = try await self.load(albums: ["FEmusic_liked_albums": (200, Self.emptyTrustedPage)])
        #expect(content.albums.isEmpty)
        #expect(content.albumsSource == .dedicated)
    }

    @Test
    func failedDedicatedRequestFallsBackToLanding() async throws {
        let (content, _) = try await self.load(albums: ["FEmusic_liked_albums": (400, [:])])
        #expect(content.albums.map(\.id) == ["MPRELANDING"])
        #expect(content.albumsSource == .landingFallback)
    }

    @Test
    func failedContinuationIsPartialAndMergesLanding() async throws {
        let (content, _) = try await self.load(albums: [
            "FEmusic_liked_albums": (200, Self.page(["MPREA"], next: "page-2")),
            "page-2": (400, [:]),
        ])
        #expect(content.albums.map(\.id) == ["MPREA", "MPRELANDING"])
        #expect(content.albumsSource == .partial)
    }

    @Test(.timeLimit(.minutes(1)))
    func initialRequestsOverlap() async throws {
        let server = InnerTubeServer { request in
            switch request.body["browseId"].string {
            case "FEmusic_library_landing": (200, Self.page(["MPRELANDING"]))
            case "FEmusic_liked_albums": (200, Self.page(["MPREA"]))
            default: (200, [:])
            }
        }
        MockURLProtocol.holdResponses(for: server.session, untilRequests: 5)
        let content = try await server.client(authenticated: true).getLibraryContent()
        #expect(content.albums.map(\.id) == ["MPREA"])
        #expect(content.albumsSource == .dedicated)
        #expect(server.requests.count == 5)
    }

    @Test(.timeLimit(.minutes(1)))
    func landingFailureCancelsOtherRequests() async throws {
        let server = InnerTubeServer { request in
            guard request.body["browseId"].string == "FEmusic_library_landing" else { throw MockURLProtocol.NoResponse() }
            return (400, [:])
        }
        MockURLProtocol.holdResponses(for: server.session, untilRequests: 5)
        let client = try await server.client(authenticated: true)
        let error = await #expect(throws: YTMusicError.self) { try await client.getLibraryContent() }
        guard case .apiError(_, code: 400) = error else {
            Issue.record("Expected the landing error, got \(String(describing: error))")
            return
        }
    }
}
