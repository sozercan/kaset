import SwiftUI

enum HomeSectionsKind {
    case feed(MusicFeedRoot)
    case moodCategory(title: String)

    struct EmptyState {
        let title: LocalizedStringKey
        let systemImage: String
        let description: String
    }

    var loadingMessage: String? {
        switch self {
        case .feed(.home): nil
        case .feed(.explore): String(localized: "Loading explore content...")
        case .feed(.charts): String(localized: "Loading charts...")
        case .feed(.moodsAndGenres): String(localized: "Loading moods & genres...")
        case .feed(.newReleases): String(localized: "Loading new releases...")
        case let .moodCategory(title): String(localized: "Loading \(title)...")
        }
    }

    var emptyState: EmptyState? {
        switch self {
        case .feed(.moodsAndGenres):
            EmptyState(title: "No Moods & Genres Available", systemImage: "guitars", description: String(localized: "Content may not be available in your region."))
        case .moodCategory:
            EmptyState(title: "No Content Available", systemImage: "music.note", description: String(localized: "No songs or playlists found in this category."))
        case .feed:
            nil
        }
    }

    var isHome: Bool {
        if case .feed(.home) = self {
            true
        } else {
            false
        }
    }

    var isRoot: Bool {
        if case .feed = self {
            true
        } else {
            false
        }
    }

    var hasContextMenu: Bool {
        if case .feed(.moodsAndGenres) = self {
            false
        } else {
            true
        }
    }

    var scrollViewIdentifier: String {
        switch self {
        case let .feed(root): root.scrollViewIdentifier
        case .moodCategory: "moodCategoryView.scrollView"
        }
    }
}

struct HomeSectionsPage: View {
    let kind: HomeSectionsKind
    let viewModel: PagedViewModel<HomeSection>
    let navigate: ContextMenuNavigate
    @Environment(\.mainWindowScale) private var scale
    @Environment(PlayerService.self) private var playerService

    var body: some View {
        FeedStateView(state: self.viewModel.loadingState, requiresConnection: self.kind.isRoot, retry: self.refresh) {
            if let message = self.kind.loadingMessage {
                LoadingView(message)
            } else {
                SkeletonShelvesView()
            }
        } content: {
            if self.viewModel.items.isEmpty, let empty = self.kind.emptyState {
                VStack(spacing: 16) {
                    ContentUnavailableView(empty.title, systemImage: empty.systemImage, description: Text(empty.description))
                    self.footer
                }
            } else {
                self.refreshable(self.shelves)
            }
        }
    }

    private var shelves: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 32) {
                if self.kind.isHome {
                    HomeFavoritesShelf(navigate: self.navigate)
                }
                ForEach(self.viewModel.items) { section in
                    HomeItemShelfSection(section: section, contentInset: DetailContentLayout.horizontalInset, actions: self.actions)
                        .task {
                            if self.kind.isHome {
                                await self.prefetchImages(for: section)
                            }
                        }
                }
                self.footer
            }
            .padding(.vertical, 20)
        }
        .topFade(style: .themeOnly)
        .accessibilityIdentifier(self.kind.scrollViewIdentifier)
    }

    @ViewBuilder
    private var footer: some View {
        if self.kind.isRoot, self.viewModel.hasMore || self.viewModel.loadingState == .loadingMore {
            LoadMoreFooter(
                isLoading: self.viewModel.loadingState == .loadingMore,
                title: "Load More",
                loadingTitle: "Loading more...",
                autoLoad: true,
                autoLoadTrigger: self.viewModel.items.count
            ) {
                await self.viewModel.loadMore()
            }
        }
    }

    @ViewBuilder
    private func refreshable(_ content: some View) -> some View {
        if self.kind.isHome {
            content.pullToRefresh { await self.viewModel.refresh() }
        } else {
            content.refreshable { await self.viewModel.refresh() }
        }
    }

    private var actions: HomeItemShelfActions {
        let client = self.viewModel.client
        let playerService = self.playerService
        return HomeItemShelfActions(
            activate: self.activate,
            playPlaylist: { item in
                guard case let .playlist(playlist) = item, SongActionsHelper.canQuickPlayPlaylist(playlist) else { return nil }
                return { SongActionsHelper.playPlaylist(playlist, client: client, playerService: playerService) }
            },
            contextMenu: self.kind.hasContextMenu ? { item in
                AnyView(HomeSectionItemContextMenu(item: item, client: client, play: { self.activate(item) }, navigate: self.navigate))
            } : nil
        )
    }

    private func activate(_ item: HomeSectionItem) {
        switch item {
        case let .song(song):
            Task { await self.playerService.playWithRadio(song: song) }
        case let .playlist(playlist):
            self.navigate(playlist)
        case let .album(album):
            self.navigate(album.detailPlaylist())
        case let .artist(artist):
            self.navigate(artist)
        }
    }

    private func refresh() {
        Task { await self.viewModel.refresh() }
    }

    private func prefetchImages(for section: HomeSection) async {
        let urls = section.items.prefix(6).compactMap { $0.isVideoSong ? nil : $0.thumbnailURL?.highQualityThumbnailURL }
        guard !Task.isCancelled, !urls.isEmpty else { return }
        let side = self.scale.scaled(HomeItemCell.artworkHeight)
        await ImageCache.shared.prefetch(urls: urls, targetSize: CGSize(width: side, height: side), maxConcurrent: 2)
    }
}

private struct HomeFavoritesShelf: View {
    let navigate: ContextMenuNavigate
    @Environment(AuthService.self) private var authService
    @Environment(FavoritesManager.self) private var favoritesManager

    var body: some View {
        if self.authService.hasPersonalAccount, self.favoritesManager.isVisible {
            FavoritesSection(onNavigate: self.navigate, contentInset: DetailContentLayout.horizontalInset)
                .staggeredAppearance(index: 0)
        }
    }
}
