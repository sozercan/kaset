import Foundation
import Synchronization
import Testing
@testable import Kaset

@Suite(.tags(.api), .timeLimit(.minutes(1)))
@MainActor
struct LibraryContentLoaderTests {
    private typealias Make = InnerTubeFixtures

    private struct ConcurrencyMetrics: Sendable {
        var inFlight = 0
        var maxInFlight = 0
        var initialBrowseIds: Set<String> = []
    }

    private struct DelayedLoadResult {
        let content: LibraryContentParser.LibraryContent
        let maxInFlight: Int
        let initialBrowseIds: Set<String>
        let elapsed: Duration
    }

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
        #expect(Set(server.requests.compactMap { $0.body["browseId"].string }) == [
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

    @Test
    func loadsAllFiveBrowseEndpointsConcurrentlyAndCutsLatency() async throws {
        let perRequestDelay = Duration.milliseconds(60)
        let expectedBrowseIds: Set = [
            "FEmusic_library_landing",
            "FEmusic_liked_playlists",
            "FEmusic_liked_albums",
            "FEmusic_library_corpus_artists",
            Playlist.uploadedSongsBrowseID,
        ]

        let singlePage = try await self.loadDelayed(
            delay: perRequestDelay,
            albums: ["FEmusic_liked_albums": (200, Self.page(["MPREA"]))]
        )
        #expect(singlePage.content.albums.map(\.id) == ["MPREA"])
        #expect(singlePage.content.albumsSource == .dedicated)
        #expect(singlePage.initialBrowseIds == expectedBrowseIds)
        #expect(singlePage.maxInFlight == 5)
        #expect(singlePage.elapsed < perRequestDelay * 3)

        let paged = try await self.loadDelayed(
            delay: perRequestDelay,
            albums: [
                "FEmusic_liked_albums": (200, Self.page(["MPREA"], next: "page-2")),
                "page-2": (200, Self.continuation(["MPREB"], next: "page-3")),
                "page-3": (200, Self.continuation(["MPREC"], next: nil)),
            ]
        )
        #expect(paged.content.albums.map(\.id) == ["MPREA", "MPREB", "MPREC"])
        #expect(paged.content.albumsSource == .dedicated)
        #expect(paged.initialBrowseIds == expectedBrowseIds)
        #expect(paged.maxInFlight == 5)
        #expect(paged.elapsed < perRequestDelay * 5)
    }

    @Test
    func landingFailureCancelsSiblingRequestsAndPropagatesError() async throws {
        let server = InnerTubeServer { _ in (200, [:]) }
        let client = try await server.client(authenticated: true)
        let startedSiblings = LockedCounter()
        let cancelledSiblings = LockedCounter()
        let allSiblingsStarted = AsyncGate()

        client.transport.fetchHandler = { request, _ in
            let body = (try? request.httpBody.map(JSON.init(data:))) ?? .null
            if body["browseId"].string == "FEmusic_library_landing" {
                await allSiblingsStarted.wait()
                return .success(.status(400))
            }
            if startedSiblings.increment() == 4 {
                await allSiblingsStarted.open()
            }
            do {
                try await Task.sleep(for: .seconds(5))
                return .success(.json(.success([:])))
            } catch {
                cancelledSiblings.increment()
                return .failure(URLError(.cancelled))
            }
        }

        do {
            _ = try await client.getLibraryContent()
            Issue.record("Expected landing failure to throw")
        } catch let error as YTMusicError {
            guard case let .apiError(_, code) = error else {
                Issue.record("Expected apiError, got \(error)")
                return
            }
            #expect(code == 400)
        }
        #expect(cancelledSiblings.count == 4)
    }

    private func loadDelayed(
        delay: Duration,
        albums: [String: (Int, JSON)]
    ) async throws -> DelayedLoadResult {
        let server = InnerTubeServer { _ in (200, [:]) }
        let client = try await server.client(authenticated: true)
        let state = Mutex(ConcurrencyMetrics())

        client.transport.fetchHandler = { request, _ in
            let body = (try? request.httpBody.map(JSON.init(data:))) ?? .null
            let browseId = body["browseId"].string
            state.withLock { metrics in
                metrics.inFlight += 1
                metrics.maxInFlight = max(metrics.maxInFlight, metrics.inFlight)
                if let browseId {
                    metrics.initialBrowseIds.insert(browseId)
                }
            }
            defer { state.withLock { $0.inFlight -= 1 } }
            do {
                try await Task.sleep(for: delay)
            } catch {
                return .failure(URLError(.cancelled))
            }
            if browseId == "FEmusic_library_landing" {
                return .success(.json(.success(Self.page(["MPRELANDING"]))))
            }
            let key = body["continuation"].string ?? browseId ?? ""
            let (status, json) = albums[key] ?? (200, [:])
            return (200 ... 299).contains(status) ? .success(.json(.success(json))) : .success(.status(status))
        }

        let start = ContinuousClock.now
        let content = try await client.getLibraryContent()
        let elapsed = ContinuousClock.now - start
        let metrics = state.withLock { $0 }
        return DelayedLoadResult(content: content, maxInFlight: metrics.maxInFlight, initialBrowseIds: metrics.initialBrowseIds, elapsed: elapsed)
    }
}
