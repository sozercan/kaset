import Foundation
import Testing
@testable import Kaset

@Suite(.serialized, .tags(.viewModel), .timeLimit(.minutes(1)))
@MainActor
struct PagedViewModelTests {
    let client = MockYTMusicClient()

    private func section(_ title: String) -> HomeSection {
        TestFixtures.makeHomeSection(id: title, title: title)
    }

    @Test("Load shows the first page and pages forward one continuation per demand")
    func loadAndLoadMore() async {
        self.client.sectionResponses[.charts] = Page(items: [self.section("A")], next: "c1")
        self.client.sectionContinuations["c1"] = Page(items: [self.section("B")], next: "c2")
        self.client.sectionContinuations["c2"] = Page(items: [self.section("C")])
        let viewModel = PagedViewModel(feed: .charts, client: self.client)
        #expect(viewModel.loadingState == .idle)

        await viewModel.load()
        #expect(viewModel.loadingState == .loaded)
        #expect(viewModel.items.map(\.title) == ["A"])
        #expect(viewModel.hasMore)
        #expect(self.client.sectionsCalls.count == 1)

        await viewModel.loadMore()
        await viewModel.loadMore()
        #expect(viewModel.items.map(\.title) == ["A", "B", "C"])
        #expect(!viewModel.hasMore)
        #expect(self.client.sectionsCalls.map(\.continuation) == [nil, "c1", "c2"])

        await viewModel.loadMore()
        #expect(self.client.sectionsCalls.count == 3)
    }

    @Test("A failed first load reports an error and a failed continuation keeps the page")
    func failures() async {
        self.client.shouldThrowError = YTMusicError.networkError(underlying: URLError(.notConnectedToInternet))
        let viewModel = PagedViewModel(feed: .newReleases, client: self.client)
        await viewModel.load()
        guard case .error = viewModel.loadingState else {
            Issue.record("Expected error state, got \(viewModel.loadingState)")
            return
        }

        self.client.shouldThrowError = nil
        self.client.sectionResponses[.newReleases] = Page(items: [self.section("A")], next: "c1")
        await viewModel.refresh()
        self.client.shouldThrowError = YTMusicError.unknown(message: "boom")
        await viewModel.loadMore()
        #expect(viewModel.loadingState == .loaded)
        #expect(viewModel.items.map(\.title) == ["A"])
        #expect(viewModel.hasMore)
    }

    @Test("Concurrent loads share one request")
    func concurrentLoadsCoalesce() async {
        let gate = AsyncGate()
        self.client.beforeSectionsReturn = { _ in await gate.wait() }
        self.client.sectionResponses[.moodsAndGenres] = Page(items: [self.section("A")])
        let viewModel = PagedViewModel(feed: .moodsAndGenres, client: self.client)

        let first = Task { await viewModel.load() }
        while self.client.sectionsCalls.isEmpty {
            await Task.yield()
        }
        #expect(viewModel.loadingState == .loading)
        let second = Task { await viewModel.load() }
        await Task.yield()
        await gate.open()
        await first.value
        await second.value

        #expect(self.client.sectionsCalls.count == 1)
        #expect(viewModel.items.map(\.title) == ["A"])
    }

    @Test("Refresh supersedes an in-flight load and restarts from the first page")
    func refreshSupersedesLoad() async {
        let gate = AsyncGate()
        self.client.beforeSectionsReturn = { call in
            if !call.forceRefresh {
                await gate.wait()
            }
        }
        self.client.sectionResponses[.home] = Page(items: [self.section("Fresh")])
        let viewModel = PagedViewModel(feed: .home, client: self.client)

        let load = Task { await viewModel.load() }
        await Task.yield()
        await viewModel.refresh()
        await gate.open()
        await load.value

        #expect(viewModel.items.map(\.title) == ["Fresh"])
        #expect(self.client.sectionsCalls.map(\.forceRefresh) == [false, true])
    }

    @Test("Only Home bypasses the cache on refresh")
    func homeForcesRefresh() async {
        await PagedViewModel(feed: .home, client: self.client).refresh()
        await PagedViewModel(feed: .charts, client: self.client).refresh()
        #expect(self.client.sectionsCalls.map(\.forceRefresh) == [true, false])
    }

    @Test("Explore hides the page shortcuts the sidebar already has, on every page")
    func exploreDropsPageShortcuts() async {
        let shortcuts = HomeSection(id: "shortcuts", title: "Featured", items: [.link(BrowseLink(title: "Charts", endpoint: BrowseEndpoint(browseId: "FEmusic_charts")))])
        let moods = HomeSection(id: "moods", title: "Moods", items: [
            .link(BrowseLink(title: "Chill", endpoint: BrowseEndpoint(browseId: "FEmusic_moods_and_genres_category", params: "chill"))),
        ])
        self.client.sectionResponses[.explore] = Page(items: [shortcuts, self.section("Charts")], next: "c1")
        self.client.sectionContinuations["c1"] = Page(items: [shortcuts, moods])
        let viewModel = PagedViewModel(feed: .explore, client: self.client)

        await viewModel.load()
        await viewModel.loadMore()

        #expect(viewModel.items.map(\.title) == ["Charts", "Moods"])
    }

    @Test("A browse link loads its endpoint under its title")
    func browseLink() async {
        self.client.moodCategoryResponses["chill"] = HomeResponse(sections: [self.section("Chill mix")])
        let link = BrowseLink(title: "Chill", endpoint: BrowseEndpoint(browseId: "FEmusic_moods_and_genres_category", params: "chill"))
        let viewModel = PagedViewModel(link: link, client: self.client)

        await viewModel.load()

        #expect(viewModel.title == "Chill")
        #expect(viewModel.items.map(\.title) == ["Chill mix"])
        #expect(self.client.moodCategoryParams == ["chill"])
    }

    @Test("Top songs show seed songs, then the full list, and keep the seed when the fetch fails or is empty")
    func topSongs() async {
        let seed = TestFixtures.makeSongs(count: 2)
        let destination = TopSongsDestination(
            artistId: "UC1",
            artistName: "Artist",
            title: "Top songs",
            songs: seed,
            songsBrowseId: "VLsongs",
            songsParams: nil
        )
        let viewModel = PagedViewModel(topSongs: destination, client: self.client)
        #expect(viewModel.items.map(\.videoId) == seed.map(\.videoId))

        await viewModel.load()
        #expect(viewModel.items.map(\.videoId) == seed.map(\.videoId))

        let all = TestFixtures.makeSongs(count: 5)
        self.client.artistSongs["VLsongs"] = all
        await viewModel.refresh()
        #expect(viewModel.items.map(\.videoId) == all.map(\.videoId))

        self.client.shouldThrowError = YTMusicError.unknown(message: "boom")
        await viewModel.refresh()
        #expect(viewModel.loadingState == .loaded)
        #expect(viewModel.items.map(\.videoId) == seed.map(\.videoId))
    }

    @Test("Reset and replace drop in-flight work")
    func resetAndReplace() async {
        self.client.sectionResponses[.charts] = Page(items: [self.section("A")])
        let viewModel = PagedViewModel(feed: .charts, client: self.client)
        await viewModel.load()

        viewModel.reset()
        #expect(viewModel.loadingState == .idle)
        #expect(viewModel.items.isEmpty)

        viewModel.replace(with: Page(items: [self.section("B")], next: "n"))
        #expect(viewModel.loadingState == .loaded)
        #expect(viewModel.items.map(\.title) == ["B"])
        #expect(viewModel.hasMore)
    }
}
