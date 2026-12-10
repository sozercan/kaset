import Foundation
import Testing
@testable import Kaset

@Suite(.serialized, .tags(.viewModel), .timeLimit(.minutes(1)))
@MainActor
struct HistoryViewModelTests {
    let client = MockYTMusicClient()
    let viewModel: HistoryViewModel

    init() {
        HistoryViewModel.playbackRefreshDelay = .milliseconds(1)
        HistoryViewModel.playbackRefreshRetryDelay = .milliseconds(1)
        self.viewModel = HistoryViewModel(client: self.client)
    }

    private func section(_ title: String) -> HomeSection {
        TestFixtures.makeHomeSection(id: title, title: title)
    }

    private func loadTwoPages() async {
        self.client.sectionResponses[.history] = Page(items: [self.section("Today")], next: "c1")
        self.client.sectionContinuations["c1"] = Page(items: [self.section("Yesterday")])
        await self.viewModel.load()
        await self.viewModel.loadMore()
    }

    @Test("Load and load more page through history one continuation at a time")
    func loadAndLoadMore() async {
        await self.loadTwoPages()
        #expect(self.viewModel.loadingState == .loaded)
        #expect(self.viewModel.items.map(\.title) == ["Today", "Yesterday"])
        #expect(!self.viewModel.hasMore)
        #expect(self.client.sectionsCalls.map(\.continuation) == [nil, "c1"])
    }

    @Test("Refresh keeps loaded pages when the first page is unchanged and replaces them when it changes")
    func refreshPreservesOrReplaces() async {
        await self.loadTwoPages()

        #expect(await self.viewModel.refresh() == false)
        #expect(self.viewModel.items.map(\.title) == ["Today", "Yesterday"])
        #expect(self.client.sectionsCalls.last?.forceRefresh == true)

        self.client.sectionResponses[.history] = Page(items: [self.section("Just now")], next: "c1")
        #expect(await self.viewModel.refresh() == true)
        #expect(self.viewModel.items.map(\.title) == ["Just now"])
        #expect(self.viewModel.hasMore)
    }

    @Test("Load more is blocked while a refresh is in flight")
    func loadMoreBlockedDuringRefresh() async {
        self.client.sectionResponses[.history] = Page(items: [self.section("Today")], next: "c1")
        await self.viewModel.load()
        let gate = AsyncGate()
        self.client.beforeSectionsReturn = { _ in await gate.wait() }

        let refresh = Task { await self.viewModel.refresh() }
        await Task.yield()
        #expect(self.viewModel.isRefreshingHistory)
        await self.viewModel.loadMore()
        await gate.open()
        _ = await refresh.value

        #expect(!self.client.sectionsCalls.contains { $0.continuation != nil })
    }

    @Test("A load failure surfaces an error state")
    func loadError() async {
        self.client.shouldThrowError = YTMusicError.networkError(underlying: URLError(.timedOut))
        await self.viewModel.load()
        guard case .error = self.viewModel.loadingState else {
            Issue.record("Expected error state")
            return
        }
    }

    @Test("Playback refresh runs once per new video and retries when history has not caught up")
    func playbackRefresh() async throws {
        self.client.sectionResponses[.history] = Page(items: [self.section("Today")])
        await self.viewModel.load()
        self.viewModel.syncObservedPlayback(videoId: "a")
        let baseline = self.client.sectionsCalls.count

        self.viewModel.schedulePlaybackRefreshIfNeeded(for: "a")
        self.viewModel.schedulePlaybackRefreshIfNeeded(for: "b")
        try await Task.sleep(for: .milliseconds(200))
        #expect(self.client.sectionsCalls.count == baseline + 2)

        self.client.sectionResponses[.history] = Page(items: [self.section("Now playing")])
        self.viewModel.schedulePlaybackRefreshIfNeeded(for: "c")
        try await Task.sleep(for: .milliseconds(200))
        #expect(self.client.sectionsCalls.count == baseline + 3)
        #expect(self.viewModel.items.map(\.title) == ["Now playing"])
    }
}
