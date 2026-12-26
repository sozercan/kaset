import Foundation
import Observation

@MainActor
@Observable
final class PagedViewModel<Item: Sendable> {
    typealias Fetch = @MainActor (_ continuation: String?, _ refresh: Bool) async throws -> Page<Item>

    let client: any YTMusicClientProtocol
    let title: String
    private var pages = Loadable<Page<Item>>.idle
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
        self.pages.value?.items ?? self.seed
    }

    var hasMore: Bool {
        self.pages.value?.next != nil
    }

    var loadingState: LoadingState {
        self.pages.state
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
        guard self.task == nil, let next = self.pages.value?.next else { return }
        await self.run(continuation: next, refresh: false)
    }

    func reset() {
        self.task?.cancel()
        self.task = nil
        self.pages = .idle
    }

    func replace(with page: Page<Item>) {
        self.task?.cancel()
        self.task = nil
        self.pages = .loaded(page)
    }

    private func run(continuation: String?, refresh: Bool) async {
        let base = continuation == nil ? nil : self.pages.value
        self.pages = base.map(Loadable.loadingMore) ?? .loading
        let task = Task { [fetch] in try await fetch(continuation, refresh) }
        self.task = task
        let result = await task.result
        guard self.task == task else { return }
        self.task = nil
        switch (result, base) {
        case let (.success(page), nil):
            self.pages = .loaded(page)
        case let (.success(more), base?):
            self.pages = .loaded(Page(items: base.items + more.items, next: more.next))
        case let (.failure(error), nil):
            self.pages = Loadable(failure: error)
        case let (.failure, base?):
            self.pages = .loaded(base)
        }
    }
}

extension PagedViewModel where Item == HomeSection {
    convenience init(feed: MusicFeed, client: any YTMusicClientProtocol, title: String = "") {
        self.init(client: client, title: title) { continuation, refresh in
            var page = try await client.sections(feed, continuation: continuation, forceRefresh: refresh && feed == .home)
            if feed == .explore {
                page.items.removeAll(where: \.isPageDirectory)
            }
            return page
        }
    }

    convenience init(link: BrowseLink, client: any YTMusicClientProtocol) {
        self.init(feed: .page(link.endpoint), client: client, title: link.title)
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
        self.init(client: client, title: destination.title) { _, _ in
            try await Page(items: client.getArtistDiscography(browseId: destination.endpoint.browseId, params: destination.endpoint.params))
        }
    }
}

extension PagedViewModel where Item == ArtistEpisode {
    convenience init(episodes destination: ArtistSeeAllDestination, client: any YTMusicClientProtocol) {
        self.init(client: client, title: destination.title) { _, _ in
            try await Page(items: client.getArtistEpisodesList(browseId: destination.endpoint.browseId, params: destination.endpoint.params))
        }
    }
}
