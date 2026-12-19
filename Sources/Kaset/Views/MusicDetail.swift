import SwiftUI

struct MusicDetail: View {
    @Bindable var model: MainWindowModel
    @Environment(AuthService.self) private var authService
    @Environment(SidebarPinnedItemsManager.self) private var pinnedItems

    private var pages: MusicPages {
        self.model.pages
    }

    private var client: any YTMusicClientProtocol {
        self.model.services.client
    }

    var body: some View {
        Group {
            switch self.model.musicRoute {
            case let .item(item):
                self.page(item)
            case let .pinned(item):
                self.pinned(item)
            case nil:
                Text("Select an item from the sidebar", comment: "Placeholder shown when no sidebar item is selected")
                    .foregroundStyle(.secondary)
            }
        }
        .environment(\.libraryViewModel, self.pages.library)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onChange(of: self.pinnedItems.items.map(\.contentId)) { _, contentIds in
            if case let .pinned(item) = self.model.musicRoute, !contentIds.contains(item.contentId) {
                self.model.pinnedPath = NavigationPath()
            }
        }
    }

    @ViewBuilder
    private func page(_ item: NavigationItem) -> some View {
        if item.requiresSignIn, !self.authService.hasPersonalAccount {
            SignInRequiredView(
                title: String(localized: "Sign in to use \(item.displayName)"),
                message: String(localized: "Kaset works without login for public browsing, search, and playback. Sign in to access personal music collections.")
            )
        } else {
            switch item {
            case .home: MusicFeedView(.home, viewModel: self.pages.home)
            case .explore: MusicFeedView(.explore, viewModel: self.pages.explore)
            case .search: SearchView(viewModel: self.pages.search, focusTrigger: self.$model.searchFocusTrigger)
            case .charts: MusicFeedView(.charts, viewModel: self.pages.charts)
            case .moodsAndGenres: MusicFeedView(.moodsAndGenres, viewModel: self.pages.moodsAndGenres)
            case .newReleases: MusicFeedView(.newReleases, viewModel: self.pages.newReleases)
            case .podcasts: PodcastsView(viewModel: self.pages.podcasts)
            case .likedMusic: self.likedMusic
            case .library: LibraryView(viewModel: self.pages.library)
            case .history: HistoryView(viewModel: self.pages.history)
            case .downloads: DownloadsView(client: self.client)
            }
        }
    }

    private var likedMusic: some View {
        NavigationStack(path: self.$model.likedMusicPath) {
            PlaylistDetailScreen(playlist: LikedMusicPlaylist.playlist, viewModel: self.pages.likedMusic)
                .navigationDestinations(client: self.client)
        }
        .playerBarMusicNavigation(path: self.$model.likedMusicPath)
        .popsNavigationStackOnSidebarReselect(path: self.$model.likedMusicPath, for: .likedMusic)
        .navigationSwipeBack(path: self.$model.likedMusicPath)
    }

    private func pinned(_ item: SidebarPinnedItem) -> some View {
        NavigationStack(path: self.$model.pinnedPath) {
            PlaylistDetailScreen(
                playlist: item.playlistRoute,
                viewModel: PlaylistDetailViewModel(playlist: item.playlistRoute, client: self.client)
            )
            .id(item.contentId)
            .navigationDestinations(client: self.client)
        }
        .playerBarMusicNavigation(path: self.$model.pinnedPath)
        .navigationSwipeBack(path: self.$model.pinnedPath)
        .environment(\.onPlaylistDeleted) { self.model.musicRoute = .item(.home) }
    }
}
