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

    private func song(_ id: String) -> Song {
        Song(id: id, title: id, artists: [.artist(Artist(id: "UC1", name: "Artist"))], videoId: id)
    }

    private func entry(_ id: String, set: String) -> PlaylistEntry {
        PlaylistEntry(self.song(id), setVideoId: set)
    }

    private func editable(_ entries: [PlaylistEntry]) -> PlaylistDetailViewModel {
        let playlist = Playlist(id: "VLPL1", title: "Playlist", description: nil, thumbnailURL: nil, trackCount: entries.count, canDelete: true)
        self.client.playlistDetails[playlist.id] = TrackCollectionDetail(collection: .playlist(playlist), entries: entries)
        return PlaylistDetailViewModel(collection: .playlist(playlist), client: self.client, likeStatusManager: self.likes)
    }

    private func viewModel(
        _ id: PlaylistID = "VLPL1",
        tracks: [Song],
        pages: [[Song]] = [],
        trackCount: Int? = nil
    ) -> PlaylistDetailViewModel {
        let playlist = Playlist(
            id: id,
            title: "Playlist",
            description: nil,
            thumbnailURL: nil,
            trackCount: trackCount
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
            playlist: Playlist(id: route.id, title: nil, description: nil, thumbnailURL: nil, trackCount: nil),
            tracks: [self.song("a")]
        )
        let viewModel = PlaylistDetailViewModel(collection: .playlist(route), client: self.client, likeStatusManager: self.likes)
        await viewModel.load()
        #expect(viewModel.playlistDetail?.collection.displayTitle == "Route Title")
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

    @Test("Pagination keeps a song the playlist holds twice and loads the rest on demand")
    func pagination() async {
        let viewModel = self.viewModel(tracks: [self.song("a")], pages: [[self.song("a"), self.song("b")], [self.song("c")]])
        await viewModel.load()
        #expect(viewModel.hasMore)
        #expect(self.client.getPlaylistContinuationCallCount == 0)

        viewModel.loadMoreIfNeeded(appearingAt: 0, of: viewModel.playlistDetail?.tracks.count ?? 0)
        await viewModel.loadMore()
        #expect(viewModel.playlistDetail?.tracks.map(\.videoId) == ["a", "a", "b"])

        await viewModel.loadAllRemaining()
        #expect(viewModel.playlistDetail?.tracks.map(\.videoId) == ["a", "a", "b", "c"])
        #expect(!viewModel.hasMore)
        #expect(self.client.getPlaylistContinuationCallCount == 2)
    }

    @Test("A page adds a second copy of a song but not a row that is already loaded")
    func pagesByRow() async {
        let viewModel = self.editable([self.entry("a", set: "s1")])
        self.client.playlistContinuationTracks["VLPL1"] = [[self.song("placeholder")]]
        self.client.forcedPlaylistContinuationResponses = [
            PlaylistContinuationResponse(entries: [self.entry("a", set: "s1"), self.entry("a", set: "s2")], continuationToken: nil),
        ]
        await viewModel.load()
        await viewModel.loadAllRemaining()
        #expect(viewModel.playlistDetail?.entries.map(\.setVideoId) == ["s1", "s2"])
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
        let viewModel = self.editable([self.entry("a", set: "s1"), self.entry("b", set: "s2")])
        await viewModel.load()
        let gate = AsyncGate()
        self.client.removeSongFromPlaylistHandler = { _, _, _ in
            await gate.wait()
            if shouldFail {
                throw URLError(.notConnectedToInternet)
            }
        }
        let task = Task { try await viewModel.remove(self.entry("a", set: "s1")) }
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

    @Test("Refinement removes the suggested copy and reports partial failures")
    @available(macOS 26.0, *)
    func refinementRemovals() async {
        let viewModel = self.editable([self.entry("dup", set: "s1"), self.entry("dup", set: "s2"), self.entry("other", set: "s3")])
        await viewModel.load()
        self.client.removeSongFromPlaylistHandler = { _, setVideoId, _ in
            if setVideoId == "s3" {
                throw URLError(.notConnectedToInternet)
            }
        }
        let removals = PlaylistChanges.entries([3, 2, 2, 9, 0, .min, .max], in: viewModel.playlistDetail?.entries ?? [])
        #expect(removals.map(\.setVideoId) == ["s2", "s3"])
        let outcome = await PlaylistDetailView.applyPlaylistRefinementRemovals(removals, canEdit: true, viewModel: viewModel, libraryViewModel: nil)
        #expect(outcome.failed == [self.entry("other", set: "s3").occurrence])
        #expect(outcome.errorMessage != nil)
        #expect(viewModel.playlistDetail?.entries.map(\.setVideoId) == ["s1", "s3"])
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

    @Test("Liked Music requested by another account is neither shown nor recorded")
    func likedMusicAcrossAccounts() async {
        let viewModel = self.viewModel(LikedMusicPlaylist.playlist.id, tracks: [self.song("a")], pages: [[self.song("b")]])
        let likes = self.likes
        self.client.playlists.beforeGetPlaylistReturn = { _ in await likes.setActiveAccountID("other") }
        await viewModel.load()
        #expect(viewModel.loadingState == .idle)
        #expect(likes.statuses.isEmpty)

        self.client.playlists.beforeGetPlaylistReturn = nil
        await viewModel.ensureLoaded()
        #expect(viewModel.loadingState == .loaded)
        self.client.playlists.beforePlaylistContinuationReturn = { _ in await likes.setActiveAccountID("third") }
        await viewModel.loadMore()
        #expect(likes.statuses.isEmpty)
        #expect(viewModel.loadingState == .idle && !viewModel.hasMore)

        await viewModel.ensureLoaded()
        #expect(viewModel.loadingState == .loaded)
        likes.setActiveAccountID("fourth")
        await viewModel.loadMore()
        #expect(viewModel.loadingState == .idle)
        #expect(self.client.playlists.getPlaylistContinuationTokens.count == 1)

        await viewModel.ensureLoaded()
        let loads = self.client.playlists.getPlaylistIds.count
        likes.setActiveAccountID("fifth")
        await viewModel.ensureLoaded()
        #expect(self.client.playlists.getPlaylistIds.count == loads + 1)
        #expect(viewModel.loadingState == .loaded)
    }
}
