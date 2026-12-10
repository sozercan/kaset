import Foundation
import Observation

@MainActor
@Observable
final class PagedViewModel<Item: Sendable> {
    typealias Fetch = @MainActor (_ continuation: String?, _ refresh: Bool) async throws -> Page<Item>

    private enum Phase {
        case idle
        case loading
        case loaded(Page<Item>)
        case failed(LoadingError)
    }

    let client: any YTMusicClientProtocol
    let title: String
    private var phase = Phase.idle
    private var isLoadingMore = false
    private let seed: [Item]
    @ObservationIgnored private let fetch: Fetch
    @ObservationIgnored private var task: Task<Page<Item>, any Error>?

    init(client: any YTMusicClientProtocol, title: String = "", seed: [Item] = [], fetch: @escaping Fetch) {
        self.client = client
        self.title = title
        self.seed = seed
        self.fetch = fetch
    }

    var items: [Item] {
        self.page?.items ?? self.seed
    }

    var hasMore: Bool {
        self.page?.next != nil
    }

    var loadingState: LoadingState {
        switch self.phase {
        case .idle: .idle
        case .loading: .loading
        case .loaded: self.isLoadingMore ? .loadingMore : .loaded
        case let .failed(error): .error(error)
        }
    }

    private var page: Page<Item>? {
        guard case let .loaded(page) = self.phase else { return nil }
        return page
    }

    func load() async {
        if let task = self.task {
            _ = await task.result
            return
        }
        await self.run(continuation: nil, refresh: false)
    }

    func refresh() async {
        self.task?.cancel()
        await self.run(continuation: nil, refresh: true)
    }

    func loadMore() async {
        guard self.task == nil, let next = self.page?.next else { return }
        await self.run(continuation: next, refresh: false)
    }

    func reset() {
        self.task?.cancel()
        self.task = nil
        self.isLoadingMore = false
        self.phase = .idle
    }

    func replace(with page: Page<Item>) {
        self.task?.cancel()
        self.task = nil
        self.isLoadingMore = false
        self.phase = .loaded(page)
    }

    private func run(continuation: String?, refresh: Bool) async {
        let base = continuation == nil ? nil : self.page
        if base == nil {
            self.phase = .loading
        }
        self.isLoadingMore = base != nil
        let task = Task { [fetch] in try await fetch(continuation, refresh) }
        self.task = task
        let result = await task.result
        guard self.task == task else { return }
        self.task = nil
        self.isLoadingMore = false
        switch (result, base) {
        case let (.success(page), nil):
            self.phase = .loaded(page)
        case let (.success(more), base?):
            self.phase = .loaded(Page(items: base.items + more.items, next: more.next))
        case (.failure(is CancellationError), nil):
            self.phase = .idle
        case let (.failure(error), nil):
            self.phase = .failed(LoadingError(from: error))
        case (.failure, _?):
            break
        }
    }
}

extension PagedViewModel where Item == HomeSection {
    convenience init(feed: MusicFeed, client: any YTMusicClientProtocol, title: String = "") {
        self.init(client: client, title: title) { continuation, refresh in
            var page = try await client.sections(feed, continuation: continuation, forceRefresh: refresh && feed == .home)
            if feed == .explore {
                page.items.removeAll { $0.title.lowercased() == "charts" }
            }
            return page
        }
    }

    convenience init(category: MoodCategory, client: any YTMusicClientProtocol) {
        self.init(feed: .moodCategory(browseId: category.browseId, params: category.params), client: client, title: category.title)
    }
}

extension PagedViewModel where Item == Song {
    convenience init(topSongs destination: TopSongsDestination, client: any YTMusicClientProtocol) {
        self.init(client: client, title: destination.title, seed: destination.songs) { _, _ in
            guard let browseId = destination.songsBrowseId,
                  let songs = try? await client.getArtistSongs(browseId: browseId, params: destination.songsParams),
                  !songs.isEmpty
            else {
                return Page(items: destination.songs)
            }
            return Page(items: songs)
        }
    }
}

extension PagedViewModel where Item == Album {
    convenience init(discography destination: ArtistSeeAllDestination, client: any YTMusicClientProtocol) {
        self.init(client: client, title: destination.sectionTitle) { _, _ in
            try await Page(items: client.getArtistDiscography(browseId: destination.endpoint.browseId, params: destination.endpoint.params))
        }
    }
}

extension PagedViewModel where Item == ArtistEpisode {
    convenience init(episodes destination: ArtistSeeAllDestination, client: any YTMusicClientProtocol) {
        self.init(client: client, title: destination.sectionTitle) { _, _ in
            try await Page(items: client.getArtistEpisodesList(browseId: destination.endpoint.browseId, params: destination.endpoint.params))
        }
    }
}
