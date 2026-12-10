import Foundation
import Observation

@MainActor
@Observable
final class HistoryViewModel {
    static var playbackRefreshDelay: Duration = .seconds(3)
    static var playbackRefreshRetryDelay: Duration = .seconds(2)

    let client: any YTMusicClientProtocol
    private(set) var isRefreshingHistory = false
    private var pages: PagedViewModel<HomeSection>
    private var firstPage: [HomeSection] = []
    private var lastSeenPlaybackVideoId: String?
    @ObservationIgnored private var playbackRefreshTask: Task<Void, Never>?

    init(client: any YTMusicClientProtocol) {
        self.client = client
        self.pages = Self.pages(client)
    }

    deinit {
        self.playbackRefreshTask?.cancel()
    }

    var loadingState: LoadingState {
        self.pages.loadingState
    }

    var items: [HomeSection] {
        self.pages.items
    }

    var hasMore: Bool {
        self.pages.hasMore
    }

    func load() async {
        let pages = self.pages
        await pages.load()
        if pages === self.pages, pages.loadingState == .loaded {
            self.firstPage = pages.items
        }
    }

    func loadMore() async {
        guard !self.isRefreshingHistory else { return }
        await self.pages.loadMore()
    }

    func reset() {
        self.playbackRefreshTask?.cancel()
        self.pages.reset()
        self.pages = Self.pages(self.client)
        self.firstPage = []
        self.isRefreshingHistory = false
        self.lastSeenPlaybackVideoId = nil
    }

    func syncObservedPlayback(videoId: String?) {
        self.lastSeenPlaybackVideoId = videoId
    }

    func schedulePlaybackRefreshIfNeeded(for videoId: String?) {
        let previous = self.lastSeenPlaybackVideoId
        self.lastSeenPlaybackVideoId = videoId
        guard let videoId, self.loadingState == .loaded, videoId != previous else { return }
        self.playbackRefreshTask?.cancel()
        self.playbackRefreshTask = Task { [weak self] in
            await self?.refreshAfterPlaybackChange()
        }
    }

    @discardableResult
    func refresh() async -> Bool {
        guard !self.isRefreshingHistory else { return false }
        self.isRefreshingHistory = true
        defer { self.isRefreshingHistory = false }
        let pages = self.pages
        guard let page = try? await self.client.sections(.history, continuation: nil, forceRefresh: true),
              pages === self.pages
        else {
            return false
        }
        let changed = !Self.sameSections(self.firstPage, page.items)
        let paginated = pages.items.count > self.firstPage.count
        self.firstPage = page.items
        if changed || !paginated {
            pages.replace(with: page)
        }
        return changed
    }

    func refreshAfterPlaybackChange() async {
        guard await (try? Task.sleep(for: Self.playbackRefreshDelay)) != nil, !Task.isCancelled else { return }
        let changed = await self.refresh()
        guard !changed, !Task.isCancelled else { return }
        guard await (try? Task.sleep(for: Self.playbackRefreshRetryDelay)) != nil, !Task.isCancelled else { return }
        await self.refresh()
    }

    private static func pages(_ client: any YTMusicClientProtocol) -> PagedViewModel<HomeSection> {
        PagedViewModel(feed: .history, client: client)
    }

    private static func sameSections(_ lhs: [HomeSection], _ rhs: [HomeSection]) -> Bool {
        lhs.count == rhs.count && zip(lhs, rhs).allSatisfy { old, new in
            old.id == new.id && old.title == new.title && old.isChart == new.isChart && old.items.map(\.id) == new.items.map(\.id)
        }
    }
}
