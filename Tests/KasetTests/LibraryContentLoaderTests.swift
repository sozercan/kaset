import Foundation
import Testing
@testable import Kaset

@Suite(.tags(.api), .timeLimit(.minutes(1)))
@MainActor
struct LibraryContentLoaderTests {
    private typealias Make = InnerTubeFixtures

    nonisolated static func album(_ id: String) -> JSON {
        let endpoint: JSON = ["browseEndpoint": ["browseId": .string(id), "browseEndpointContextSupportedConfigs": [
            "browseEndpointContextMusicConfig": ["pageType": "MUSIC_PAGE_TYPE_ALBUM"],
        ]]]
        return ["musicTwoRowItemRenderer": ["title": Make.runs(id), "subtitle": Make.runs("Album", " • ", "Artist"), "navigationEndpoint": endpoint]]
    }

    nonisolated static func grid(_ ids: [String], next: String?, key: String = "gridRenderer") -> JSON {
        let continuations: JSON = next.map { [["nextContinuationData": ["continuation": .string($0)]]] } ?? .null
        return .object([key: ["items": .array(ids.map(Self.album)), "continuations": continuations]])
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
        #expect(server.requests.compactMap { $0.body["browseId"].string } == [
            "FEmusic_library_landing", "FEmusic_liked_playlists", "FEmusic_liked_albums", "FEmusic_library_corpus_artists", Playlist.uploadedSongsBrowseID,
        ])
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
}
