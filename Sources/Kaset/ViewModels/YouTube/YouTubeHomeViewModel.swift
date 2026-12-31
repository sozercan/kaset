import Foundation
import Observation

@MainActor
@Observable
final class YouTubeHomeViewModel {
    private enum RailRefresh {
        case updated
        case unchanged
        case failed
    }

    private(set) var loadingState: LoadingState = .idle
    private(set) var isLoadingTopicRails = false
    private(set) var lastDismissal: YouTubeFeedbackDismissal?
    private(set) var feedbackFailure: UUID?
    private(set) var isUndoingDismissal = false
    private(set) var next: String?
    private var allSections: [YouTubeHomeSection] = []
    private var allVideos: [YouTubeVideo] = []
    private var shelfVideoIDs: Set<String> = []
    private var seenTokens: Set<String> = []
    private var pendingChips: [YouTubeHomeChip] = []
    private var forceRefreshTopics = false
    private var dismissals: [YouTubeFeedbackDismissal] = []
    private var feedbackInFlight: Set<String> = []
    private var requestedActivity: UUID?
    private var reflectedActivity: UUID?
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var pageTask: Task<Void, Never>?
    @ObservationIgnored private var railTask: Task<Void, Never>?
    let client: any YouTubeClientProtocol
    private let refreshDelays: (first: Duration, retry: Duration)

    init(client: any YouTubeClientProtocol, refreshDelays: (first: Duration, retry: Duration) = (.seconds(3), .seconds(2))) {
        self.client = client
        self.refreshDelays = refreshDelays
    }

    var hasMoreVideos: Bool {
        self.next != nil
    }

    var hasMoreTopicRails: Bool {
        !self.pendingChips.isEmpty
    }

    var videos: [YouTubeVideo] {
        self.allVideos.filter { !self.isDismissed($0) }
    }

    var sections: [YouTubeHomeSection] {
        self.allSections.compactMap { section in
            guard section.kind != .continueWatching else { return section }
            var section = section
            section.videos.removeAll(where: self.isDismissed)
            return section.videos.isEmpty ? nil : section
        }
    }

    func load() async {
        await self.load(forceRefresh: false)
    }

    func refresh() async {
        self.cancelLoad()
        await self.load(forceRefresh: true)
    }

    func cancelLoad() {
        [self.loadTask, self.pageTask, self.railTask].forEach { $0?.cancel() }
        (self.loadTask, self.pageTask, self.railTask) = (nil, nil, nil)
        (self.allSections, self.allVideos, self.pendingChips, self.next) = ([], [], [], nil)
        (self.isLoadingTopicRails, self.loadingState) = (false, .idle)
    }

    func loadMoreTopicRails() async {
        guard self.hasMoreTopicRails, !self.isLoadingTopicRails, self.loadTask == nil, self.pageTask == nil else { return }
        self.isLoadingTopicRails = true
        await self.own(\.pageTask) {
            var loaded = false
            while !loaded, self.hasMoreTopicRails, !Task.isCancelled {
                loaded = await self.loadTopicBatch(preservingFailures: true)
            }
            guard !Task.isCancelled else { return }
            self.isLoadingTopicRails = false
        }
    }

    func loadMore() async {
        guard self.loadingState == .loaded, let token = self.next, self.pageTask == nil else { return }
        self.loadingState = .loadingMore
        await self.own(\.pageTask) {
            await self.loadGridPages(from: token)
            guard !Task.isCancelled else { return }
            self.loadingState = .loaded
        }
    }

    func refreshContinueWatching(for activity: UUID?) {
        guard let activity, activity != self.reflectedActivity else { return }
        self.requestedActivity = activity
        guard self.loadTask == nil, self.loadingState == .loaded || self.loadingState == .loadingMore else { return }
        self.railTask?.cancel()
        self.railTask = Task { await self.reflect(activity) }
    }

    func sendFeedback(_ action: YouTubeFeedbackAction, for video: YouTubeVideo) async {
        guard self.feedbackInFlight.insert(video.videoId).inserted else { return }
        defer { self.feedbackInFlight.remove(video.videoId) }
        guard await self.send(action.feedbackToken) else { return }
        let dismissal = YouTubeFeedbackDismissal(action: action, video: video)
        self.dismissals.append(dismissal)
        self.lastDismissal = dismissal
    }

    func undoLastDismissal(id: YouTubeFeedbackDismissal.ID? = nil) async {
        guard !self.isUndoingDismissal, let dismissal = self.lastDismissal, id == nil || dismissal.id == id,
              let undoToken = dismissal.action.undoToken
        else { return }
        self.isUndoingDismissal = true
        defer { self.isUndoingDismissal = false }
        guard await self.send(undoToken) else { return }
        self.clearLastDismissal(id: dismissal.id)
        self.dismissals.removeAll { $0.id == dismissal.id }
    }

    func clearLastDismissal(id: YouTubeFeedbackDismissal.ID) {
        if self.lastDismissal?.id == id {
            self.lastDismissal = nil
        }
    }

    private func isDismissed(_ video: YouTubeVideo) -> Bool {
        self.dismissals.contains { $0.matches(video) }
    }

    private func send(_ token: String) async -> Bool {
        do {
            try await self.client.sendFeedback(token: token)
            return true
        } catch {
            if !(error is CancellationError) {
                DiagnosticsLogger.api.error("YouTube feedback failed: \(error.localizedDescription)")
                self.feedbackFailure = UUID()
            }
            return false
        }
    }

    private func own(_ slot: ReferenceWritableKeyPath<YouTubeHomeViewModel, Task<Void, Never>?>, _ work: @escaping @MainActor () async -> Void) async {
        let task = Task {
            await work()
            if !Task.isCancelled {
                self[keyPath: slot] = nil
            }
        }
        self[keyPath: slot] = task
        await task.value
    }

    private func load(forceRefresh: Bool) async {
        if let loadTask {
            await loadTask.value
            return
        }
        guard self.loadingState != .loaded, self.loadingState != .loadingMore else { return }
        await self.own(\.loadTask) { await self.performLoad(forceRefresh: forceRefresh) }
        if let requested = self.requestedActivity {
            self.refreshContinueWatching(for: requested)
        }
    }

    private func performLoad(forceRefresh: Bool) async {
        self.loadingState = .loading
        let bundle: YouTubeHomeBundle
        do {
            bundle = try await self.client.getHomeBundle(forceRefresh: forceRefresh)
        } catch {
            guard !Task.isCancelled else { return }
            DiagnosticsLogger.api.error("Failed to load YouTube home feed: \(error.localizedDescription)")
            self.loadingState = error is CancellationError ? .idle : .error(LoadingError(from: error))
            return
        }
        guard !Task.isCancelled else { return }
        self.shelfVideoIDs = Set(bundle.shelves.flatMap { $0.videos.map(\.videoId) })
        self.allVideos = bundle.feed.items.filter { !self.shelfVideoIDs.contains($0.videoId) }
        self.next = bundle.feed.next
        self.seenTokens = Set([bundle.feed.next].compactMap(\.self))
        self.allSections = bundle.shelves
        if !self.allVideos.isEmpty || !bundle.shelves.isEmpty {
            self.loadingState = .loaded
        }
        await self.loadInitialRails(bundle, forceRefresh: forceRefresh)
        if self.allVideos.isEmpty, bundle.shelves.isEmpty, !Task.isCancelled {
            await self.fillEmptyHome()
        }
        guard !Task.isCancelled else { return }
        self.loadingState = .loaded
    }

    private func loadInitialRails(_ bundle: YouTubeHomeBundle, forceRefresh: Bool) async {
        let chips = Array(bundle.chips.prefix(YouTubeHomeRails.topicCap))
        async let continueWatching = try? YouTubeHomeRails.continueWatching(self.client, forceRefresh: forceRefresh)
        let topics = await YouTubeHomeRails.topics(self.client, Array(chips.prefix(YouTubeHomeRails.batchSize)), forceRefresh: forceRefresh)
        let rail = await continueWatching
        guard !Task.isCancelled else { return }
        self.allSections = [rail].compactMap(\.self) + bundle.shelves + topics.sections
        self.pendingChips = Array(chips.dropFirst(YouTubeHomeRails.batchSize))
        self.forceRefreshTopics = forceRefresh && !self.pendingChips.isEmpty
    }

    private func fillEmptyHome() async {
        while self.sections.isEmpty, self.hasMoreTopicRails, !Task.isCancelled {
            _ = await self.loadTopicBatch(preservingFailures: false)
        }
        guard self.sections.isEmpty, !Task.isCancelled else { return }
        DiagnosticsLogger.api.info("YouTube home returned empty recommendations; loading public guest fallback rails")
        let fallback = await YouTubeHomeRails.guestFallback(self.client)
        guard !Task.isCancelled else { return }
        (self.allSections, self.next) = (fallback, nil)
    }

    private func loadTopicBatch(preservingFailures: Bool) async -> Bool {
        let batch = Array(self.pendingChips.prefix(YouTubeHomeRails.batchSize))
        self.pendingChips.removeFirst(batch.count)
        let result = await YouTubeHomeRails.topics(self.client, batch, forceRefresh: self.forceRefreshTopics)
        guard !Task.isCancelled else { return true }
        if preservingFailures {
            self.pendingChips += result.failed
        }
        self.forceRefreshTopics = self.forceRefreshTopics && !self.pendingChips.isEmpty
        self.allSections += result.sections
        return !result.sections.isEmpty || (preservingFailures && !result.failed.isEmpty)
    }

    private func loadGridPages(from token: String) async {
        var token = token
        do {
            for _ in 0 ..< 5 {
                let page = try await self.client.getFeedContinuation(continuation: token)
                guard !Task.isCancelled else { return }
                var known = self.shelfVideoIDs.union(self.allVideos.map(\.videoId))
                let fresh = page.items.filter { known.insert($0.videoId).inserted }
                self.allVideos += fresh
                self.next = page.next.flatMap { self.seenTokens.insert($0).inserted ? $0 : nil }
                guard let next = self.next, fresh.allSatisfy(self.isDismissed) else { return }
                token = next
            }
        } catch {
            guard !Task.isCancelled, !(error is CancellationError) else { return }
            DiagnosticsLogger.api.error("Failed to load more YouTube home feed: \(error.localizedDescription)")
            self.next = nil
        }
    }

    private func reflect(_ activity: UUID) async {
        guard await (try? Task.sleep(for: self.refreshDelays.first)) != nil else { return }
        var outcome = await self.rebuildContinueWatching()
        if outcome != .updated, await (try? Task.sleep(for: self.refreshDelays.retry)) != nil {
            outcome = await self.rebuildContinueWatching()
        }
        guard !Task.isCancelled, outcome != .failed else { return }
        self.reflectedActivity = activity
    }

    private func rebuildContinueWatching() async -> RailRefresh {
        guard !Task.isCancelled, self.loadingState == .loaded || self.loadingState == .loadingMore else { return .unchanged }
        let fresh: YouTubeHomeSection?
        do {
            fresh = try await YouTubeHomeRails.continueWatching(self.client, forceRefresh: true)
        } catch {
            return Task.isCancelled ? .unchanged : .failed
        }
        guard !Task.isCancelled else { return .unchanged }
        let identity = { (section: YouTubeHomeSection) in section.videos.map { "\($0.videoId):\($0.watchedPercent ?? 0)" } }
        guard self.allSections.first(where: { $0.kind == .continueWatching }).map(identity) != fresh.map(identity) else {
            return .unchanged
        }
        self.allSections = [fresh].compactMap(\.self) + self.allSections.filter { $0.kind != .continueWatching }
        return .updated
    }
}
