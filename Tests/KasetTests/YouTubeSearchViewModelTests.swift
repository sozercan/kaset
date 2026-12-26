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
        let store = YouTubeSearchHistoryStore(defaults: defaults)
        store.activate(.guest, adoptsUnowned: false)
        self.viewModel = YouTubeSearchViewModel(client: self.client, historyStore: store)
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
        #expect(self.viewModel.recentSearches.map(\.text) == ["swift"])
        #expect(self.viewModel.results.videos.map(\.videoId) == ["video-0", "video-1", "video-2"])
        #expect(self.viewModel.results.next == nil)
        #expect(self.client.calls("search") == ["search(swift,all)"])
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
        #expect(self.viewModel.visibleAccountSearchHistory.map(\.text) == ["Swift Concurrency"])
        self.viewModel.query = ""
        #expect(self.viewModel.visibleAccountSearchHistory.map(\.text) == ["Rust", "Swift Concurrency"])
    }

    @Test("The same query in other letter case is one search, everywhere")
    func queryEquality() async throws {
        self.client.searchResponse = YouTubeSearchResponse(videos: MockYouTubeClient.makeVideos(count: 1))
        self.client.accountSearchHistory = ["rust"]
        self.viewModel.query = "swift"
        await self.viewModel.search()
        self.viewModel.query = " Swift "
        #expect(self.viewModel.results.videos.count == 1)
        await self.viewModel.search()
        #expect(self.viewModel.recentSearches.map(\.text) == ["Swift"])

        self.viewModel.query = ""
        await self.viewModel.loadAccountSearchHistory(force: true)
        #expect(self.viewModel.visibleAccountSearchHistory.map(\.text) == ["rust"])
        try await self.viewModel.removeAccountSearchHistoryEntry(#require(YouTubeSearchQuery("RUST")))
        #expect(self.client.calls("removeSearchHistory") == ["removeSearchHistory(rust)"])
        #expect(YouTubeSearchQuery(" \n") == nil)
    }

    @Test("Removing account history reloads it, and a failed removal restores the entry")
    func removeAccountHistory() async throws {
        self.client.accountSearchHistory = ["one", "two"]
        await self.viewModel.loadAccountSearchHistory()
        self.client.accountSearchHistory = ["two"]

        try await self.viewModel.removeAccountSearchHistoryEntry(#require(YouTubeSearchQuery("one")))
        #expect(self.viewModel.accountSearchHistory.map(\.text) == ["two"])
        #expect(self.viewModel.searchHistoryFailure == nil)

        self.client.errors["removeSearchHistory"] = URLError(.timedOut)
        try await self.viewModel.removeAccountSearchHistoryEntry(#require(YouTubeSearchQuery("two")))
        #expect(self.viewModel.accountSearchHistory.map(\.text) == ["two"])
        #expect(self.viewModel.searchHistoryFailure != nil)
        #expect(self.client.calls("removeSearchHistory") == ["removeSearchHistory(one)", "removeSearchHistory(two)"])
    }
}
