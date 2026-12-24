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
                    .foregroundStyle(.artworkSecondary)
            }
        }
        .environment(\.libraryViewModel, self.pages.library)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onChange(of: self.pinnedItems.items.map(\.contentId)) { _, contentIds in
            if case let .pinned(item) = self.model.musicRoute, !contentIds.contains(item.contentId) {
                self.model.musicPath = NavigationPath()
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
            case .home: MusicFeedView(.home, viewModel: self.pages.home, path: self.$model.musicPath)
            case .explore: MusicFeedView(.explore, viewModel: self.pages.explore, path: self.$model.musicPath)
            case .search: SearchView(viewModel: self.pages.search, focusTrigger: self.$model.searchFocusTrigger, path: self.$model.musicPath)
            case .charts: MusicFeedView(.charts, viewModel: self.pages.charts, path: self.$model.musicPath)
            case .moodsAndGenres: MusicFeedView(.moodsAndGenres, viewModel: self.pages.moodsAndGenres, path: self.$model.musicPath)
            case .newReleases: MusicFeedView(.newReleases, viewModel: self.pages.newReleases, path: self.$model.musicPath)
            case .podcasts: PodcastsView(viewModel: self.pages.podcasts, path: self.$model.musicPath)
            case .likedMusic: self.likedMusic
            case .library: LibraryView(viewModel: self.pages.library, path: self.$model.musicPath)
            case .history: HistoryView(viewModel: self.pages.history, path: self.$model.musicPath)
            }
        }
    }

    private var likedMusic: some View {
        NavigationStack(path: self.$model.likedMusicPath) {
            PlaylistDetailScreen(viewModel: self.pages.likedMusic)
                .musicDestinations(client: self.client)
        }
        .playerBarMusicNavigation(path: self.$model.likedMusicPath)
        .navigationSwipeBack(path: self.$model.likedMusicPath)
    }

    private func pinned(_ item: SidebarPinnedItem) -> some View {
        NavigationStack(path: self.$model.musicPath) {
            PlaylistDetailScreen(viewModel: PlaylistDetailViewModel(collection: item.collection, client: self.client))
                .id([item.contentId, self.pinnedItems.owner.storageID])
                .musicDestinations(client: self.client)
        }
        .playerBarMusicNavigation(path: self.$model.musicPath)
        .navigationSwipeBack(path: self.$model.musicPath)
        .environment(\.onPlaylistDeleted) { self.model.musicRoute = .item(.home) }
    }
}
