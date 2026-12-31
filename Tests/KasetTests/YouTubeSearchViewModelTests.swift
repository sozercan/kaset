import Foundation
import Testing
@testable import Kaset

@Suite("YouTube search view model", .serialized)
@MainActor
struct YouTubeSearchViewModelTests {
    private let client = MockYouTubeClient()
    private let viewModel: YouTubeSearchViewModel

    init() throws {
        let defaults = try #require(UserDefaults(suiteName: "youtube-search-\(UUID().uuidString)"))
        self.viewModel = YouTubeSearchViewModel(client: self.client, historyStore: YouTubeSearchHistoryStore(defaults: defaults))
    }

    @Test("Search records the query, loads results, and pages without duplicate videos")
    func searchAndPage() async {
        self.client.searchResponse = YouTubeSearchResponse(videos: MockYouTubeClient.makeVideos(count: 2), next: "more")
        self.client.searchContinuations["more"] = YouTubeSearchResponse(videos: ["video-1", "video-2", "video-2"].map {
            MockYouTubeClient.makeVideo(videoId: $0)
        })
        self.viewModel.query = "  swift  "

        await self.viewModel.search()
        await self.viewModel.loadMore()

        #expect(self.viewModel.loadingState == .loaded)
        #expect(self.viewModel.recentSearches == ["swift"])
        #expect(self.viewModel.results.videos.map(\.videoId) == ["video-0", "video-1", "video-2"])
        #expect(self.viewModel.results.next == nil)
        #expect(self.client.calls("search") == ["search(swift,all)"])
    }

    @Test("Paging pauses when only Shorts are new", arguments: [false, true])
    func shortsOnlyPages(withDuplicate: Bool) async {
        let short = MockYouTubeClient.makeVideo(isShort: true)
        let original = MockYouTubeClient.makeVideo(videoId: "original", isShort: !withDuplicate)
        self.client.searchResponse = YouTubeSearchResponse(videos: [original], next: "second")
        self.client.searchContinuations["second"] = YouTubeSearchResponse(videos: [original, short], next: "third")
        self.client.searchContinuations["third"] = YouTubeSearchResponse(videos: MockYouTubeClient.makeVideos(count: 1))
        self.viewModel.query = "music"
        await self.viewModel.search()
        #expect(!self.viewModel.pageAddedNoVisibleResultsWithoutShorts)
        await self.viewModel.loadMore()
        #expect(self.viewModel.pageAddedNoVisibleResultsWithoutShorts)
        #expect(self.viewModel.results.next == "third")
        await self.viewModel.loadMore()
        #expect(!self.viewModel.pageAddedNoVisibleResultsWithoutShorts)
        #expect(self.viewModel.results.videos.contains { !$0.isShort })
    }

    @Test("Changing the filter re-runs the search; clearing the query resets results")
    func filterAndClear() async {
        self.client.searchResponse = YouTubeSearchResponse(videos: MockYouTubeClient.makeVideos(count: 1))
        self.viewModel.query = "swift"
        await self.viewModel.search()

        self.viewModel.selectedFilter = .channels
        for _ in 0 ..< 50 where self.viewModel.loadingState != .loaded {
            await Task.yield()
        }
        #expect(self.client.calls("search") == ["search(swift,all)", "search(swift,channels)"])

        self.viewModel.query = ""
        #expect(self.viewModel.results.isEmpty)
        #expect(self.viewModel.loadingState == .idle)
    }

    @Test("A failed search surfaces an error state")
    func searchFailure() async {
        self.client.errors["search"] = URLError(.timedOut)
        self.viewModel.query = "swift"
        await self.viewModel.search()
        guard case .error = self.viewModel.loadingState else {
            Issue.record("Expected error state")
            return
        }
    }

    @Test("Account history hides local duplicates and filters by the typed query")
    func accountHistoryVisibility() async {
        self.client.accountSearchHistory = ["Swift", "Rust", "Swift Concurrency"]
        self.client.searchResponse = YouTubeSearchResponse(videos: [])
        self.viewModel.query = "swift"
        await self.viewModel.search()

        #expect(await self.viewModel.loadAccountSearchHistory(force: true))
        #expect(self.viewModel.visibleAccountSearchHistory == ["Swift Concurrency"])
        self.viewModel.query = ""
        #expect(self.viewModel.visibleAccountSearchHistory == ["Rust", "Swift Concurrency"])
    }

    @Test("Removing account history reloads it, and a failed removal restores the entry")
    func removeAccountHistory() async {
        self.client.accountSearchHistory = ["one", "two"]
        await self.viewModel.loadAccountSearchHistory()
        self.client.accountSearchHistory = ["two"]

        await self.viewModel.removeAccountSearchHistoryEntry("one")
        #expect(self.viewModel.accountSearchHistory == ["two"])
        #expect(self.viewModel.searchHistoryFailure == nil)

        self.client.errors["removeSearchHistory"] = URLError(.timedOut)
        await self.viewModel.removeAccountSearchHistoryEntry("two")
        #expect(self.viewModel.accountSearchHistory == ["two"])
        #expect(self.viewModel.searchHistoryFailure != nil)
        #expect(self.client.calls("removeSearchHistory") == ["removeSearchHistory(one)", "removeSearchHistory(two)"])
    }
}
