import Foundation

@MainActor
final class MusicPages {
    let home: PagedViewModel<HomeSection>
    let explore: PagedViewModel<HomeSection>
    let charts: PagedViewModel<HomeSection>
    let moodsAndGenres: PagedViewModel<HomeSection>
    let newReleases: PagedViewModel<HomeSection>
    let search: SearchViewModel
    let podcasts: PodcastsViewModel
    let likedMusic: PlaylistDetailViewModel
    let library: LibraryViewModel
    let history: HistoryViewModel

    init(client: any YTMusicClientProtocol) {
        self.home = PagedViewModel(feed: .home, client: client)
        self.explore = PagedViewModel(feed: .explore, client: client)
        self.charts = PagedViewModel(feed: .charts, client: client)
        self.moodsAndGenres = PagedViewModel(feed: .moodsAndGenres, client: client)
        self.newReleases = PagedViewModel(feed: .newReleases, client: client)
        self.search = SearchViewModel(client: client)
        self.podcasts = PodcastsViewModel(client: client)
        self.likedMusic = PlaylistDetailViewModel(collection: .playlist(LikedMusicPlaylist.playlist), client: client)
        self.library = LibraryViewModel(client: client)
        self.history = HistoryViewModel(client: client)
    }

    var publicFeeds: [PagedViewModel<HomeSection>] {
        [self.home, self.explore, self.charts, self.moodsAndGenres, self.newReleases]
    }

    var appIntentsLibrary: AppIntentsLibrary? {
        guard self.library.loadingState == .loaded else { return nil }
        return AppIntentsLibrary(playlists: self.library.playlists, albums: self.library.albums)
    }

    func loadPersonalCollections() async {
        async let likedMusic: Void = self.likedMusic.ensureLoaded()
        if self.library.loadingState == .idle {
            await self.library.load()
        }
        await likedMusic
    }

    func refreshSignedIn() async {
        await withTaskGroup(of: Void.self) { group in
            group.addTask { await self.home.refresh() }
            group.addTask { await self.explore.refresh() }
            group.addTask { await self.library.load() }
        }
    }

    func refreshAll(includingPodcasts: Bool) async {
        await withTaskGroup(of: Void.self) { group in
            for feed in self.publicFeeds {
                group.addTask { await feed.refresh() }
            }
            if includingPodcasts {
                group.addTask { await self.podcasts.refresh() }
            }
            group.addTask { _ = await self.likedMusic.refresh() }
            group.addTask { await self.history.load() }
            group.addTask { await self.library.refresh() }
        }
    }
}
