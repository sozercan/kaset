import Foundation
import Observation

@MainActor
@Observable
final class YouTubeWatchViewModel {
    private(set) var loadingState: LoadingState = .idle
    private(set) var data: WatchNextData = .empty
    private(set) var video: YouTubePlayingVideo
    private(set) var isSubscribed = false
    private(set) var comments: YouTubeCommentsModel
    let ask: YouTubeAskViewModel
    let client: any YouTubeClientProtocol
    @ObservationIgnored private var scope: AnyHashable?
    @ObservationIgnored private var loadTask: Task<Void, Never>?

    init(video: YouTubePlayingVideo, client: any YouTubeClientProtocol) {
        self.video = video
        self.client = client
        self.comments = YouTubeCommentsModel(client: client)
        self.ask = YouTubeAskViewModel(videoID: video.videoId, client: client)
    }

    func load(scope: AnyHashable? = nil) async {
        if let scope {
            if let previous = self.scope, previous != scope {
                self.cancel()
                (self.data, self.isSubscribed, self.comments) = (.empty, false, YouTubeCommentsModel(client: self.client))
            }
            self.scope = scope
        }
        if self.loadingState == .loaded {
            await self.comments.loadInitialPageIfNeeded()
            return
        }
        self.loadTask?.cancel()
        self.ask.cancelAndDiscard()
        self.loadingState = .loading
        let task = Task { await self.performLoad() }
        self.loadTask = task
        await task.value
    }

    func cancel() {
        self.loadTask?.cancel()
        self.loadTask = nil
        self.comments.cancel()
        self.ask.cancelAndDiscard()
        self.loadingState = .idle
    }

    func toggleSubscribed() async {
        guard let channel = self.data.channel else { return }
        let wasSubscribed = self.isSubscribed
        self.isSubscribed = !wasSubscribed
        do {
            try await self.client.setSubscribed(!wasSubscribed, channelId: channel.channelId)
            HapticService.toggle()
        } catch {
            DiagnosticsLogger.api.error("Failed to change subscription: \(error.localizedDescription)")
            self.isSubscribed = wasSubscribed
        }
    }

    private func performLoad() async {
        do {
            let page = try await self.fetchPage()
            guard !Task.isCancelled else { return }
            (self.data, self.isSubscribed) = (page.data, page.data.isSubscribed)
            self.video.learn(from: page.data)
            self.comments = YouTubeCommentsModel(client: self.client, next: page.data.commentsContinuation)
            self.ask.seed(page.askBootstrap)
            self.loadingState = .loaded
            self.loadTask = nil
            await self.comments.loadInitialPageIfNeeded()
        } catch {
            guard !Task.isCancelled else { return }
            self.ask.cancelAndDiscard()
            DiagnosticsLogger.api.error("Failed to load watch-next data: \(error.localizedDescription)")
            self.loadingState = error is CancellationError ? .idle : .error(LoadingError(from: error))
            self.loadTask = nil
        }
    }

    private func fetchPage() async throws -> YouTubeWatchPage {
        do {
            return try await self.client.getWatchPage(videoId: self.video.videoId)
        } catch is CancellationError {
            await Task.yield()
            try Task.checkCancellation()
            return try await self.client.getWatchPage(videoId: self.video.videoId)
        }
    }
}
