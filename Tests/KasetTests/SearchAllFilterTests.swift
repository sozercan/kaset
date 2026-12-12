import Foundation
import Testing
@testable import Kaset

@Suite(.serialized, .tags(.viewModel), .timeLimit(.minutes(1)))
@MainActor
struct SearchAllFilterTests {
    var mockClient: MockYTMusicClient
    var viewModel: SearchViewModel

    init() {
        self.mockClient = MockYTMusicClient()
        self.viewModel = SearchViewModel(client: self.mockClient)
    }

    func waitUntil(
        _ condition: @autoclosure () -> Bool,
        description: String,
        timeout: Duration = .seconds(3)
    ) async {
        let clock = ContinuousClock()
        let deadline = clock.now + timeout

        while clock.now < deadline {
            if condition() {
                return
            }
            try? await Task.sleep(for: .milliseconds(10))
        }

        Issue.record("Timed out waiting for \(description)")
    }

    var isErrorLoadingState: Bool {
        if case .error = self.viewModel.loadingState {
            return true
        }
        return false
    }

    @Test("All filter aggregates category-specific search results when mixed search is empty")
    func allFilterAggregatesCategorySpecificSearchResults() async {
        self.mockClient.searchResponses.merge(Self.aggregateCategoryResponses()) { _, new in new }

        self.viewModel.query = "lofi"
        self.viewModel.selectedFilter = .all
        self.viewModel.searchImmediately()
        await self.waitUntil(
            self.viewModel.filteredItems.count == 9,
            description: "all-filter aggregate results"
        )

        #expect(self.viewModel.loadingState == .loaded)
        #expect(self.viewModel.filteredItems.count == 9)
        #expect(self.viewModel.results.allItems.map(\.id) == [
            "song-video-0",
            "song-video-1",
            "video-video",
            "album-MPRE-search-0",
            "artist-UC-search-0",
            "profile-UCprofile",
            "playlist-VL-search-0",
            "podcast-MPSPPLXz2p9test123",
            "episode-episode",
        ])
        #expect(self.viewModel.results.songs.count == 2)
        #expect(self.viewModel.results.videos.count == 1)
        #expect(self.viewModel.results.albums.count == 1)
        #expect(self.viewModel.results.artists.count == 1)
        #expect(self.viewModel.results.profiles.count == 1)
        #expect(self.viewModel.results.playlists.count == 1)
        #expect(self.viewModel.results.podcastShows.count == 1)
        #expect(self.viewModel.results.podcastEpisodes.count == 1)
        #expect(self.mockClient.searchQueries.count == 10)
    }

    @Test("All filter uses mixed response without category fanout when mixed has results")
    func allFilterUsesMixedResponseWithoutCategoryFanout() async {
        let mixedSong = TestFixtures.makeSong(id: "mixed-song", title: "Mixed Song")
        self.mockClient.searchResponses[.all] = SearchResponse(items: [.song(mixedSong)])
        self.mockClient.searchResponses[.songs] = SearchResponse(
            items: [.song(TestFixtures.makeSong(id: "category-song", title: "Category Song"))]
        )
        self.mockClient.searchResponses[.albums] = SearchResponse(
            items: [.album(TestFixtures.makeAlbum(id: "MPRE-category", title: "Category Album"))]
        )

        self.viewModel.query = "lofi"
        self.viewModel.selectedFilter = .all
        self.viewModel.searchImmediately()

        await self.waitUntil(
            self.viewModel.results.songs.map(\.id) == ["mixed-song"] && self.viewModel.loadingState == .loaded,
            description: "mixed-only all-filter results"
        )

        #expect(self.viewModel.results.albums.isEmpty)
        #expect(self.viewModel.shouldShowFilters == true)
        #expect(self.mockClient.searchFilters == [.all])
        #expect(self.mockClient.searchQueries.count == 1)
    }

    @Test("All filter discards delayed fallback category results after query changes")
    func allFilterDiscardsDelayedFallbackCategoryResultsAfterQueryChanges() async {
        let oldCategoryGate = AsyncGate()
        self.mockClient.beforeSearchReturn = { query, endpoint in
            if query == "old", endpoint != .all {
                await oldCategoryGate.wait()
            }
        }
        self.mockClient.searchResponses[.all] = .empty
        self.mockClient.searchResponses[.songs] = SearchResponse(
            items: [.song(TestFixtures.makeSong(id: "old-category", title: "Old Category"))]
        )

        self.viewModel.query = "old"
        self.viewModel.selectedFilter = .all
        self.viewModel.searchImmediately()
        await self.waitUntil(
            self.mockClient.searchFilters == [.all],
            description: "old mixed empty fallback started"
        )

        self.mockClient.searchResponses[.all] = SearchResponse(
            items: [.song(TestFixtures.makeSong(id: "new-mixed", title: "New Mixed"))]
        )
        self.viewModel.query = "new"
        self.viewModel.searchImmediately()
        await self.waitUntil(
            self.viewModel.results.songs.map(\.id) == ["new-mixed"],
            description: "new mixed-only all-filter results"
        )

        await oldCategoryGate.open()
        for _ in 0 ..< 10 {
            await Task.yield()
        }

        #expect(self.viewModel.results.songs.map(\.id) == ["new-mixed"])
        #expect(self.viewModel.results.songs.map(\.id).contains("old-category") == false)
        #expect(self.viewModel.loadingState == .loaded)
    }

    @Test("All filter reports error when every aggregate request fails")
    func allFilterReportsErrorWhenEveryAggregateRequestFails() async {
        self.mockClient.shouldThrowError = YTMusicError.networkError(underlying: URLError(.notConnectedToInternet))

        self.viewModel.query = "lofi"
        self.viewModel.selectedFilter = .all
        self.viewModel.searchImmediately()
        await self.waitUntil(
            self.isErrorLoadingState,
            description: "all-filter error"
        )

        guard case let .error(error) = self.viewModel.loadingState else {
            Issue.record("Expected all-filter total failure to surface an error")
            return
        }

        #expect(error.title == "Connection Error")
        #expect(error.isRetryable)
        #expect(self.viewModel.results.isEmpty)
        #expect(self.mockClient.searchQueries.count == 10)
    }

    @Test("Stale pagination cannot append into a newer search")
    func stalePaginationCannotCorruptNewerSearch() async {
        let continuationGate = AsyncGate()
        let newSong = TestFixtures.makeSong(id: "new", title: "New")
        self.stubGatedOldSearchPagination(gate: continuationGate)

        self.viewModel.query = "old"
        self.viewModel.selectedFilter = .songs
        await self.waitUntil(
            self.viewModel.loadingState == .loaded && self.viewModel.results.hasMore,
            description: "old paginated search"
        )

        let paginationTask = Task { await self.viewModel.loadMore() }
        await self.waitUntil(
            self.mockClient.getSearchContinuationTokens == ["old-page-two"],
            description: "stale continuation request"
        )
        #expect(self.viewModel.loadingState == .loadingMore)
        #expect(self.viewModel.results.allItems.map(\.id) == ["song-old"])

        self.mockClient.searchResponses[.songs] = SearchResponse(items: [.song(newSong)])
        self.viewModel.query = "new"
        self.viewModel.searchImmediately()
        await self.waitUntil(
            self.viewModel.results.songs.map(\.id) == ["new"],
            description: "new search results"
        )

        await continuationGate.open()
        await paginationTask.value

        #expect(self.viewModel.results.allItems.map(\.id) == ["song-new"])
        #expect(self.viewModel.loadingState == .loaded)
    }

    @Test("Load more uses explicit continuation and preserves first occurrence order")
    func loadMoreUsesExplicitContinuationAndDeduplicates() async {
        let first = TestFixtures.makeSong(id: "first", title: "First")
        let second = TestFixtures.makeSong(id: "second", title: "Second")
        self.mockClient.searchResponses[.songs] = SearchResponse(
            items: [.song(first)],
            continuationToken: "page-two"
        )
        self.mockClient.searchContinuationResponses["page-two"] = SearchResponse(
            items: [.song(first), .song(second)],
            continuationToken: nil
        )

        self.viewModel.query = "ordered"
        self.viewModel.selectedFilter = .songs
        await self.waitUntil(
            self.viewModel.loadingState == .loaded && self.viewModel.results.hasMore,
            description: "initial paginated search"
        )

        await self.viewModel.loadMore()

        #expect(self.mockClient.getSearchContinuationTokens == ["page-two"])
        #expect(self.viewModel.results.allItems.map(\.id) == ["song-first", "song-second"])
        #expect(self.viewModel.results.hasMore == false)
    }

    func stubGatedOldSearchPagination(gate: AsyncGate) {
        let oldSong = TestFixtures.makeSong(id: "old", title: "Old")
        let staleSong = TestFixtures.makeSong(id: "stale", title: "Stale")
        self.mockClient.searchResponses[.songs] = SearchResponse(
            items: [.song(oldSong)],
            continuationToken: "old-page-two"
        )
        self.mockClient.searchContinuationResponses["old-page-two"] = SearchResponse(
            items: [.song(staleSong)],
            continuationToken: nil
        )
        self.mockClient.beforeSearchContinuationReturn = { token in
            if token == "old-page-two" {
                await gate.wait()
            }
        }
    }

    static func aggregateCategoryResponses() -> [SearchFilter: SearchResponse] {
        let playlistsResponse = TestFixtures.makeSearchResponse(songCount: 0, albumCount: 0, artistCount: 0, playlistCount: 1)
        return [
            .all: .empty,
            .songs: TestFixtures.makeSearchResponse(songCount: 2, albumCount: 0, artistCount: 0, playlistCount: 0),
            .videos: SearchResponse(items: [.video(Song(
                id: "video",
                title: "Video",
                artists: [],
                videoId: "video",
                musicVideoType: .ugc
            ))]),
            .albums: TestFixtures.makeSearchResponse(songCount: 0, albumCount: 1, artistCount: 0, playlistCount: 0),
            .artists: TestFixtures.makeSearchResponse(songCount: 0, albumCount: 0, artistCount: 1, playlistCount: 0),
            .profiles: SearchResponse(items: [.profile(Artist(id: "UCprofile", name: "Profile", profileKind: .profile))]),
            .featuredPlaylists: playlistsResponse,
            .communityPlaylists: playlistsResponse,
            .podcasts: SearchResponse(items: [.podcastShow(TestFixtures.makePodcastShow())]),
            .episodes: SearchResponse(items: [.podcastEpisode(Self.aggregateEpisode)]),
        ]
    }

    static let aggregateEpisode = PodcastEpisode(
        id: "episode",
        title: "Episode",
        showTitle: "Show",
        showBrowseId: "MPSPPshow",
        description: nil,
        thumbnailURL: nil,
        publishedDate: nil,
        duration: nil,
        durationSeconds: nil,
        playbackProgress: 0,
        isPlayed: false
    )
}
