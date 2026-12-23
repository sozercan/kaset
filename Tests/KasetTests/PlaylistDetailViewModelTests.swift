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
        Song(id: id, title: id, artists: [.artist(Artist(id: "UC1", name: "Artist"))], videoId: id, playlistSetVideoId: set)
    }

    private func viewModel(
        _ id: PlaylistID = "VLPL1",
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
        self.client.playlistDetails[id] = TrackCollectionDetail(playlist: playlist, tracks: tracks)
        self.client.playlistContinuationTracks[id] = pages
        return PlaylistDetailViewModel(collection: .playlist(playlist), client: self.client, likeStatusManager: self.likes)
    }

    @Test("Load publishes the playlist or an error")
    func loadAndError() async {
        let viewModel = self.viewModel(tracks: [self.song("a")])
        #expect(viewModel.loadingState == .idle)
        await viewModel.ensureLoaded()
        #expect(viewModel.loadingState == .loaded)
        #expect(viewModel.playlistDetail?.tracks.map(\.videoId) == ["a"])
        #expect(!viewModel.hasMore)

        let missing = PlaylistDetailViewModel(collection: .playlist(TestFixtures.makePlaylist(id: "VL-missing")), client: self.client)
        await missing.load()
        guard case .error = missing.loadingState else {
            Issue.record("Expected error state")
            return
        }
    }

    @Test("Unknown titles and missing artwork fall back to the navigated playlist")
    func metadataFallback() async {
        let route = TestFixtures.makePlaylist(id: "VLPL-meta", title: "Route Title")
        self.client.playlistDetails[route.id] = TrackCollectionDetail(
            playlist: Playlist(id: route.id, title: "Unknown Playlist", description: nil, thumbnailURL: nil, trackCount: nil),
            tracks: [self.song("a")]
        )
        let viewModel = PlaylistDetailViewModel(collection: .playlist(route), client: self.client, likeStatusManager: self.likes)
        await viewModel.load()
        #expect(viewModel.playlistDetail?.collection.title == "Route Title")
        #expect(viewModel.playlistDetail?.collection.thumbnailURL == route.thumbnailURL)
        #expect(viewModel.playlistDetail?.collection.playlist?.author?.name == route.author?.name)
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

    @Test("A repeated continuation cursor stops pagination")
    func repeatedCursor() async {
        let viewModel = self.viewModel(tracks: [self.song("a")], pages: [[self.song("b")]])
        let token = "mock-playlist-continuation|PL1|0"
        self.client.forcedPlaylistContinuationResponses = [
            PlaylistContinuationResponse(tracks: [self.song("b")], continuationToken: token),
        ]
        await viewModel.load()
        await viewModel.loadAllRemaining()
        #expect(viewModel.playlistDetail?.tracks.map(\.videoId) == ["a", "b"])
        #expect(!viewModel.hasMore)
        #expect(self.client.getPlaylistContinuationCallCount == 1)
    }

    @Test("Refresh reloads from scratch")
    func refresh() async {
        let viewModel = self.viewModel(tracks: [self.song("a")])
        await viewModel.load()
        self.client.playlistDetails["VLPL1"] = TrackCollectionDetail(playlist: TestFixtures.makePlaylist(id: "VLPL1"), tracks: [self.song("b")])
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
        #expect(viewModel.playlistDetail?.collection.trackCount == 1)
        #expect(await !viewModel.refresh())

        await gate.open()
        #expect(try await task.value == !shouldFail)
        await viewModel.waitForTrackRemovalToFinish()
        #expect(!viewModel.isRemovingTrack)
        #expect(viewModel.playlistDetail?.tracks.count == (shouldFail ? 2 : 1))
        #expect(self.client.removeSongFromPlaylistCalls.map(\.setVideoId) == ["s1"])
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
        #expect(viewModel.playlistDetail?.collection.trackCount == 2)
    }
}
