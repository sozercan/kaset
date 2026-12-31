import Foundation
import Testing
@testable import Kaset

@Suite(.tags(.viewModel), .timeLimit(.minutes(1)))
@MainActor
struct PlaylistDetailViewModelTests {
    let client = MockYTMusicClient()
    let likes = SongLikeStatusManager()

    init() {
        self.likes.setClient(self.client)
    }

    private func song(_ id: String, set: String? = nil) -> Song {
        Song(id: id, title: id, artists: [Artist(id: "UC1", name: "Artist")], videoId: id, playlistSetVideoId: set)
    }

    private func viewModel(
        _ id: String = "VLPL1",
        tracks: [Song],
        pages: [[Song]] = [],
        trackCount: Int? = nil,
        canDelete: Bool = false
    ) -> PlaylistDetailViewModel {
        let playlist = Playlist(
            id: id,
            title: "Playlist",
            description: nil,
            thumbnailURL: nil,
            trackCount: trackCount,
            canDelete: canDelete
        )
        self.client.playlistDetails[id] = PlaylistDetail(playlist: playlist, tracks: tracks)
        self.client.playlistContinuationTracks[id] = pages
        return PlaylistDetailViewModel(playlist: playlist, client: self.client, likeStatusManager: self.likes)
    }

    @Test("Load publishes the playlist or an error")
    func loadAndError() async {
        let viewModel = self.viewModel(tracks: [self.song("a")])
        #expect(viewModel.loadingState == .idle)
        await viewModel.ensureLoaded()
        #expect(viewModel.loadingState == .loaded)
        #expect(viewModel.playlistDetail?.tracks.map(\.videoId) == ["a"])
        #expect(!viewModel.hasMore)

        let missing = PlaylistDetailViewModel(playlist: TestFixtures.makePlaylist(id: "VL-missing"), client: self.client)
        await missing.load()
        guard case .error = missing.loadingState else {
            Issue.record("Expected error state")
            return
        }
    }

    @Test("Unknown titles and missing artwork fall back to the navigated playlist")
    func metadataFallback() async {
        let route = TestFixtures.makePlaylist(id: "VLPL-meta", title: "Route Title")
        self.client.playlistDetails[route.id] = PlaylistDetail(
            playlist: Playlist(id: route.id, title: "Unknown Playlist", description: nil, thumbnailURL: nil, trackCount: nil),
            tracks: [self.song("a")]
        )
        let viewModel = PlaylistDetailViewModel(playlist: route, client: self.client, likeStatusManager: self.likes)
        await viewModel.load()
        #expect(viewModel.playlistDetail?.title == "Route Title")
        #expect(viewModel.playlistDetail?.thumbnailURL == route.thumbnailURL)
        #expect(viewModel.playlistDetail?.author?.name == route.author?.name)
    }

    @Test("Pages opened without a title fall back to the one album their tracks share", arguments: [
        ("OLAK5uy_test123", ["Shared Album", "Shared Album"], "Shared Album"),
        ("OLAK5uy_test123", ["First Album", "Second Album"], "Unknown Playlist"),
        ("VLPL-untitled", ["Shared Album", "Shared Album"], "Unknown Playlist"),
    ])
    func untitledPageTitle(id: String, trackAlbums: [String], expected: String) async {
        let route = Playlist(id: id, title: "", description: nil, thumbnailURL: nil, trackCount: nil)
        let tracks = trackAlbums.enumerated().map { index, title in
            Song(id: "\(index)", title: "Track", artists: [], album: TestFixtures.makeAlbum(title: title), videoId: "\(index)")
        }
        self.client.playlistDetails[id] = PlaylistDetail(
            playlist: Playlist(id: id, title: "Unknown Playlist", description: nil, thumbnailURL: nil, trackCount: nil),
            tracks: tracks
        )
        let viewModel = PlaylistDetailViewModel(playlist: route, client: self.client, likeStatusManager: self.likes)
        await viewModel.load()
        #expect(viewModel.playlistDetail?.title == expected)
    }

    @Test("Radio playlists load every track from the queue API")
    func radioPlaylist() async {
        let viewModel = self.viewModel("RDCLAK-radio", tracks: [self.song("a")])
        self.client.playlistAllTracks["RDCLAK-radio"] = [self.song("a"), self.song("b")]
        await viewModel.load()
        #expect(viewModel.playlistDetail?.tracks.map(\.videoId) == ["a", "b"])
        #expect(!viewModel.hasMore)
    }

    @Test("Pagination appends new tracks, skips duplicates, and loads the rest on demand")
    func pagination() async {
        let viewModel = self.viewModel(tracks: [self.song("a")], pages: [[self.song("a"), self.song("b")], [self.song("c")]])
        await viewModel.load()
        #expect(viewModel.hasMore)
        #expect(self.client.getPlaylistContinuationCallCount == 0)

        viewModel.loadMoreIfNeeded(appearingAt: 0, of: viewModel.playlistDetail?.tracks.count ?? 0)
        await viewModel.loadMore()
        #expect(viewModel.playlistDetail?.tracks.map(\.videoId) == ["a", "b"])

        await viewModel.loadAllRemaining()
        #expect(viewModel.playlistDetail?.tracks.map(\.videoId) == ["a", "b", "c"])
        #expect(!viewModel.hasMore)
        #expect(self.client.getPlaylistContinuationCallCount == 2)
    }
}

extension PlaylistDetailViewModelTests {
    @Test("Search loads later matches in bounded batches and can continue on demand")
    func searchPages() async throws {
        let pages = ["b", "c", "target", "e", "f"].map { [self.song($0)] }
        let model = self.viewModel(tracks: [self.song("a")], pages: pages)
        await model.load()
        await model.loadSearchPages()
        #expect(self.client.getPlaylistContinuationCallCount == 3)
        #expect(model.hasMore)
        let tracks = try #require(model.playlistDetail?.tracks)
        #expect(try await PlaylistTrackFilter().matches(.init(tracks: tracks), query: "target") == [3])
        await model.loadSearchPages()
        #expect(self.client.getPlaylistContinuationCallCount == 5)
        #expect(!model.hasMore)
    }

    @Test("A new search joins an in-flight page and continues after the previous query is cancelled")
    func searchDuringPendingPage() async {
        let model = self.viewModel(tracks: [self.song("a")], pages: [[self.song("b")], [self.song("target")]])
        await model.load()
        let started = AsyncGate()
        let release = AsyncGate()
        self.client.beforePlaylistContinuationReturn = { _ in
            await started.open()
            await release.wait()
        }
        let previous = Task { await model.loadSearchPages() }
        await started.wait()
        previous.cancel()
        Task { await release.open() }
        await model.loadSearchPages()
        await previous.value
        #expect(self.client.getPlaylistContinuationCallCount == 2)
        #expect(model.playlistDetail?.tracks.last?.videoId == "target")
    }

    @Test("A repeated continuation cursor stops pagination")
    func repeatedCursor() async {
        let viewModel = self.viewModel(tracks: [self.song("a")], pages: [[self.song("b")]])
        let token = "mock-playlist-continuation|VLPL1|0"
        self.client.forcedPlaylistContinuationResponses = [
            PlaylistContinuationResponse(tracks: [self.song("b")], continuationToken: token),
        ]
        await viewModel.load()
        await viewModel.loadAllRemaining()
        #expect(viewModel.playlistDetail?.tracks.map(\.videoId) == ["a", "b"])
        #expect(!viewModel.hasMore)
        #expect(viewModel.paginationInterrupted)
        #expect(self.client.getPlaylistContinuationCallCount == 1)
    }

    @Test("Refresh reloads from scratch")
    func refresh() async {
        let viewModel = self.viewModel(tracks: [self.song("a")])
        await viewModel.load()
        self.client.playlistDetails["VLPL1"] = PlaylistDetail(playlist: TestFixtures.makePlaylist(id: "VLPL1"), tracks: [self.song("b")])
        #expect(await viewModel.refresh())
        #expect(viewModel.playlistDetail?.tracks.map(\.videoId) == ["b"])
    }

    @Test("Removing a track hides it immediately and restores it if the request fails", arguments: [false, true])
    func removeTrack(shouldFail: Bool) async throws {
        let viewModel = self.viewModel(tracks: [self.song("a", set: "s1"), self.song("b", set: "s2")], trackCount: 2, canDelete: true)
        await viewModel.load()
        let gate = AsyncGate()
        self.client.removeSongFromPlaylistHandler = { _, _, _ in
            await gate.wait()
            if shouldFail {
                throw URLError(.notConnectedToInternet)
            }
        }
        let task = Task { try await viewModel.removeTrack(self.song("a", set: "s1")) }
        try await Task.sleep(for: .milliseconds(20))
        #expect(viewModel.isRemovingTrack)
        #expect(viewModel.playlistDetail?.tracks.map(\.videoId) == ["b"])
        #expect(viewModel.playlistDetail?.trackCount == 1)
        #expect(await !viewModel.refresh())

        await gate.open()
        #expect(try await task.value == !shouldFail)
        await viewModel.waitForTrackRemovalToFinish()
        #expect(!viewModel.isRemovingTrack)
        #expect(viewModel.playlistDetail?.tracks.count == (shouldFail ? 2 : 1))
        #expect(self.client.removeSongFromPlaylistCalls.map(\.setVideoId) == ["s1"])
    }

    @Test("Playlist controls follow playability even when only the last song can play", arguments: [0, 1, 20000])
    @available(macOS 26.0, *)
    func headerAvailability(unavailableCount: Int) {
        let playlist = TestFixtures.makePlaylist()
        let view = PlaylistDetailView(playlist: playlist, viewModel: PlaylistDetailViewModel(playlist: playlist, client: self.client))
        var unavailable = self.song("unavailable")
        unavailable.isPlayable = false
        let tracks = Array(repeating: unavailable, count: unavailableCount)
        var starts: [Int] = []
        let disabled = view.header(PlaylistDetail(playlist: playlist, tracks: tracks)) { starts.append($0) }
        disabled.onPlay()
        #expect(starts.isEmpty)
        #expect(!disabled.hasPlayableTracks)
        #expect(disabled.playableTracks().isEmpty)

        let enabled = view.header(PlaylistDetail(playlist: playlist, tracks: tracks + [self.song("last")])) { starts.append($0) }
        enabled.onPlay()
        #expect(starts == [unavailableCount])
        #expect(enabled.hasPlayableTracks)
        #expect(enabled.playableTracks().map(\.videoId) == ["last"])
    }

    @Test("Search scopes header controls to the playable results")
    @available(macOS 26.0, *)
    func filteredHeader() {
        let playlist = TestFixtures.makePlaylist()
        let view = PlaylistDetailView(playlist: playlist, viewModel: PlaylistDetailViewModel(playlist: playlist, client: self.client))
        var unavailable = self.song("unavailable")
        unavailable.isPlayable = false
        let detail = PlaylistDetail(playlist: playlist, tracks: [self.song("unmatched"), unavailable, self.song("match")])
        let header = view.header(detail, rows: .matches([1, 2])) { _ in Issue.record("Unexpected full playlist playback") }
        #expect(header.matchCount == 2)
        #expect(header.playableTracks().map(\.videoId) == ["match"])
        let empty = view.header(detail, rows: .matches([1])) { _ in Issue.record("No playable matches") }
        #expect(!empty.hasPlayableTracks)
        empty.onPlay()
        empty.onShuffle()
    }

    @Test("Playlist queue actions preserve duplicate entries and fill only missing metadata")
    @available(macOS 26.0, *)
    func headerQueueActions() throws {
        let harness = PlayerHarness()
        defer { harness.tearDown() }
        let playlist = TestFixtures.makePlaylist()
        let view = PlaylistDetailView(playlist: playlist, viewModel: PlaylistDetailViewModel(playlist: playlist, client: self.client))
        let first = Song(id: "dup", title: "First", artists: [], videoId: "dup", playlistSetVideoId: "s1")
        var second = TestFixtures.makeSong(id: "dup")
        second.playlistSetVideoId = "s2"
        second.album = TestFixtures.makeAlbum()
        var unavailable = self.song("unavailable")
        unavailable.isPlayable = false
        let detail = PlaylistDetail(playlist: playlist, tracks: [unavailable, first, second], libraryTargetId: "target")
        var startedAt: Int?
        let header = view.header(detail) { startedAt = $0 }
        header.onPlay()
        #expect(startedAt == 1)

        harness.player.appendToQueue(PlayerHarness.songs("a", "b"))
        harness.player.queueEditor.insertNextInQueue(header.playableTracks())
        harness.player.appendToQueue(header.playableTracks())
        let queue = harness.player.queue
        try #require(queue.map(\.videoId) == ["a", "dup", "dup", "b", "dup", "dup"])
        #expect(queue.compactMap(\.playlistSetVideoId) == ["s1", "s2", "s1", "s2"])
        #expect(queue[1].artists.first?.name == playlist.author?.name)
        #expect(queue[1].thumbnailURL == playlist.thumbnailURL)
        #expect(queue[1].album?.libraryTargetId == "target")
        #expect(queue[2].artists == second.artists)
        #expect(queue[2].thumbnailURL == second.thumbnailURL)
        #expect(queue[2].album?.id == second.album?.id)
    }

    @Test("Refinement removals report partial failures")
    @available(macOS 26.0, *)
    func refinementRemovals() async {
        let tracks = [self.song("dup", set: "s1"), self.song("dup", set: "s2"), self.song("other", set: "s3")]
        let viewModel = self.viewModel(tracks: tracks, canDelete: true)
        await viewModel.load()
        self.client.removeSongFromPlaylistHandler = { _, setVideoId, _ in
            if setVideoId == "s3" {
                throw URLError(.notConnectedToInternet)
            }
        }
        guard let detail = viewModel.playlistDetail else {
            Issue.record("Expected loaded detail")
            return
        }
        let outcome = await PlaylistDetailView.applyPlaylistRefinementRemovals(
            ["dup", "other"],
            detail: detail,
            viewModel: viewModel,
            libraryViewModel: nil
        )
        #expect(outcome.removedAny)
        #expect(outcome.remainingRemovals == ["other"])
        #expect(outcome.errorMessage != nil)
        #expect(viewModel.playlistDetail?.tracks.compactMap(\.playlistSetVideoId) == ["s2", "s3"])
    }

    @Test("Liked Music applies local likes and unlikes to the loaded tracks")
    func likedMusic() async {
        let viewModel = self.viewModel(LikedMusicPlaylist.playlist.id, tracks: [self.song("a"), self.song("b")], trackCount: 2)
        await viewModel.load()
        #expect(self.likes.isLiked(self.song("a")))

        _ = await self.likes.enqueueRating(self.song("new"), status: .like).value
        _ = await self.likes.enqueueRating(self.song("a"), status: .indifferent).value
        #expect(viewModel.playlistDetail?.tracks.map(\.videoId) == ["new", "b"])
        #expect(viewModel.playlistDetail?.trackCount == 2)
    }
}
