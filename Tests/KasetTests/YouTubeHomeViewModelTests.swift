import Foundation
import Testing
@testable import Kaset

@Suite("YouTube home view model", .serialized)
@MainActor
struct YouTubeHomeViewModelTests {
    private let client = MockYouTubeClient()

    private func makeViewModel() -> YouTubeHomeViewModel {
        YouTubeHomeViewModel(client: self.client, refreshDelays: (.zero, .zero))
    }

    private static func video(_ id: String, channel: String = "UCtest", watched: Int? = nil) -> YouTubeVideo {
        MockYouTubeClient.makeVideo(videoId: id, channelId: channel, watchedPercent: watched)
    }

    private static func action(_ kind: YouTubeFeedbackAction.Kind) -> YouTubeFeedbackAction {
        YouTubeFeedbackAction(
            kind: kind, title: "Hide", feedbackToken: "feedback-\(kind)", undoToken: "undo-\(kind)", confirmationText: nil, undoTitle: nil
        )
    }

    @Test("Load builds Continue Watching, shelves, and the first topic batch; the grid excludes shelf videos")
    func loadBuildsRails() async {
        let shelf = YouTubeHomeSection(id: "shelf", title: "Shelf", videos: [Self.video("s1")], kind: .shelf)
        self.client.homeBundle = YouTubeHomeBundle(
            feed: Page(items: [Self.video("s1"), Self.video("g1")], next: "c1"),
            chips: (0 ..< 3).map { YouTubeHomeChip(title: "Topic \($0)", continuation: "tok-\($0)") },
            shelves: [shelf]
        )
        self.client.feeds[.history] = Page(items: [
            Self.video("half", watched: 50), Self.video("done", watched: 100), Self.video("new"),
            MockYouTubeClient.makeVideo(videoId: "short", isShort: true, watchedPercent: 30),
        ])
        self.client.topicPages = ["tok-0": Page(items: [Self.video("t0")]), "tok-1": Page(items: [])]
        let viewModel = self.makeViewModel()

        await viewModel.load()

        #expect(viewModel.loadingState == .loaded)
        #expect(viewModel.videos.map(\.videoId) == ["g1"])
        #expect(viewModel.sections.map(\.id) == ["continue-watching", "shelf", "topic-Topic 0"])
        #expect(viewModel.sections.first?.videos.map(\.videoId) == ["half"])
        #expect(viewModel.hasMoreTopicRails)
        #expect(viewModel.hasMoreVideos)
    }

    @Test("Paging skips pages without new videos, keeps the cursor, and stops on a cycle")
    func pagingStopsOnStalledAndCyclicCursors() async {
        let existing = Self.video("existing-0")
        self.client.homeBundle = YouTubeHomeBundle(feed: Page(items: [existing], next: "c1"))
        for index in 1 ... 5 {
            self.client.continuations["c\(index)"] = Page(items: [existing], next: "c\(index + 1)")
        }
        self.client.continuations["c6"] = Page(items: [Self.video("fresh-6")], next: "c7")
        self.client.continuations["c7"] = Page(items: [Self.video("fresh-7")], next: "c7")
        let viewModel = self.makeViewModel()
        await viewModel.load()

        await viewModel.loadMore()
        #expect(viewModel.videos.map(\.videoId) == ["existing-0"])
        #expect(viewModel.hasMoreVideos)
        await viewModel.loadMore()
        #expect(viewModel.videos.map(\.videoId) == ["existing-0", "fresh-6"])
        await viewModel.loadMore()
        #expect(viewModel.videos.map(\.videoId) == ["existing-0", "fresh-6", "fresh-7"])
        #expect(!viewModel.hasMoreVideos)
    }

    @Test("An empty home falls back to guest destination rails")
    func emptyHomeFallsBack() async {
        self.client.feeds[.destination(.news)] = Page(items: [Self.video("news")])
        let viewModel = self.makeViewModel()

        await viewModel.load()

        #expect(viewModel.sections.map(\.id) == ["guest-news"])
        #expect(!viewModel.hasMoreVideos)
    }

    @Test("A cancelled page load does not change the feed that replaced it")
    func cancelledPageLoad() async {
        self.client.homeBundle = YouTubeHomeBundle(feed: Page(items: [Self.video("a")], next: "c1"))
        let viewModel = self.makeViewModel()
        await viewModel.load()
        self.client.errors["continuation(c1)"] = URLError(.timedOut)
        self.client.gate = { call in
            guard call.hasSuffix("(c1)") else { return }
            self.client.gate = nil
            await viewModel.refresh()
        }

        await viewModel.loadMore()

        #expect(viewModel.loadingState == .loaded)
        #expect(viewModel.videos.map(\.videoId) == ["a"])
        #expect(viewModel.hasMoreVideos)
    }

    @Test("A load failure surfaces an error state")
    func loadFailure() async {
        self.client.errors["home"] = URLError(.notConnectedToInternet)
        let viewModel = self.makeViewModel()
        await viewModel.load()
        guard case .error = viewModel.loadingState else {
            Issue.record("Expected error state")
            return
        }
    }

    @Test("Dismissing a channel hides its videos everywhere except Continue Watching, and undo restores them")
    func dismissAndUndo() async throws {
        let video = Self.video("a", channel: "UCa")
        self.client.homeBundle = YouTubeHomeBundle(
            feed: Page(items: [video, Self.video("b", channel: "UCa"), Self.video("c", channel: "UCc")]),
            shelves: [YouTubeHomeSection(id: "shelf", title: "Shelf", videos: [Self.video("d", channel: "UCa")], kind: .shelf)]
        )
        self.client.feeds[.history] = Page(items: [Self.video("cw", channel: "UCa", watched: 40)])
        let viewModel = self.makeViewModel()
        await viewModel.load()

        await viewModel.sendFeedback(Self.action(.dontRecommendChannel), for: video)
        #expect(viewModel.videos.map(\.videoId) == ["c"])
        #expect(viewModel.sections.map(\.id) == ["continue-watching"])
        let dismissal = try #require(viewModel.lastDismissal)
        #expect(dismissal.canUndo)

        await viewModel.undoLastDismissal(id: dismissal.id)
        #expect(viewModel.lastDismissal == nil)
        #expect(viewModel.videos.map(\.videoId) == ["a", "b", "c"])
        #expect(self.client.calls("feedback") == ["feedback(feedback-dontRecommendChannel)", "feedback(undo-dontRecommendChannel)"])
    }

    @Test("A failed feedback request keeps the video and signals the failure")
    func feedbackFailure() async {
        let video = Self.video("a")
        self.client.homeBundle = YouTubeHomeBundle(feed: Page(items: [video]))
        let viewModel = self.makeViewModel()
        await viewModel.load()
        self.client.errors["feedback"] = URLError(.timedOut)

        await viewModel.sendFeedback(Self.action(.notInterested), for: video)

        #expect(viewModel.videos.map(\.videoId) == ["a"])
        #expect(viewModel.lastDismissal == nil)
        #expect(viewModel.feedbackFailure != nil)
    }

    @Test("Watch activity refreshes Continue Watching from uncached history")
    func continueWatchingRefresh() async {
        self.client.homeBundle = YouTubeHomeBundle(feed: Page(items: [Self.video("g")]))
        self.client.feeds[.history] = Page(items: [Self.video("old", watched: 20)])
        let viewModel = self.makeViewModel()
        await viewModel.load()
        self.client.feeds[.history] = Page(items: [Self.video("new", watched: 10), Self.video("old", watched: 20)])

        viewModel.refreshContinueWatching(for: UUID())
        for _ in 0 ..< 200 where viewModel.sections.first?.videos.count != 2 {
            await Task.yield()
        }

        #expect(viewModel.sections.first?.videos.map(\.videoId) == ["new", "old"])
        #expect(self.client.calls("feed").last == "feed(history,true)")
    }
}
