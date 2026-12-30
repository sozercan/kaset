import SwiftUI

struct LibraryView: View {
    @Environment(\.mainWindowScale) private var scale
    @State private var viewModel: LibraryViewModel
    @Environment(PlayerService.self) private var playerService
    @Environment(\.usesLegacyMacOS15UI) private var usesLegacyMacOS15UI
    @State private var networkMonitor = NetworkMonitor.shared

    @State private var navigationPath = NavigationPath()
    @State private var selectedFilter: LibraryFilter = .all

    private var libraryItemSize: CGFloat { self.scale.scaled(160) }
    private var libraryItemSpacing: CGFloat { self.scale.scaled(18) }
    private var libraryItemCardHeight: CGFloat { self.scale.scaled(222) }

    init(viewModel: LibraryViewModel) {
        _viewModel = State(initialValue: viewModel)
    }

    var body: some View {
        NavigationStack(path: self.$navigationPath) {
            self.rootContent
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .deepColorText()
                .localizedNavigationTitle("Library")
                .swipeBackNavigationDestination(for: Playlist.self) { playlist in
                    self.playlistDestination(playlist)
                        .environment(\.libraryViewModel, self.viewModel)
                }
                .swipeBackNavigationDestination(for: Artist.self) { artist in
                    ArtistDetailView(
                        artist: artist,
                        viewModel: ArtistDetailViewModel(
                            artist: artist,
                            client: self.viewModel.client,
                            libraryViewModel: self.viewModel
                        )
                    )
                }
                .swipeBackNavigationDestination(for: TopSongsDestination.self) { destination in
                    TopSongsView(
                        viewModel: PagedViewModel(
                            topSongs: destination,
                            client: self.viewModel.client
                        )
                    )
                }
                .swipeBackNavigationDestination(for: PodcastShow.self) { show in
                    PodcastShowView(show: show, client: self.viewModel.client)
                }
                .playerBarMusicNavigation(path: self.$navigationPath)
        }
        .playerBarMusicNavigation(path: self.$navigationPath)
        .environment(\.libraryViewModel, self.viewModel)
        .playerBarSafeArea {
            PlayerBar()
                .playerBarMusicNavigation(path: self.$navigationPath)
        }
        .task {
            if self.viewModel.loadingState == .idle {
                await self.viewModel.load()
            }
            await self.viewModel.reloadIfNeededOnActivation()
        }
        .task(id: "\(self.navigationPath.count)-\(self.viewModel.needsReloadOnActivation)") {
            guard self.navigationPath.isEmpty else { return }
            await self.viewModel.reloadIfNeededOnActivation()
        }
        .refreshable {
            await self.viewModel.refresh()
        }
        .popsNavigationStackOnSidebarReselect(path: self.$navigationPath, for: .library)
        .navigationSwipeBack(path: self.$navigationPath)
    }

    @ViewBuilder
    private var rootContent: some View {
        if !self.networkMonitor.isConnected {
            ErrorView(
                title: String(localized: "No Connection"),
                message: String(localized: "Please check your internet connection and try again.")
            ) {
                Task { await self.viewModel.refresh() }
            }
        } else {
            switch self.viewModel.loadingState {
            case .idle, .loading:
                LoadingView(String(localized: "Loading your library..."))
            case .loaded, .loadingMore:
                self.contentView
            case let .error(error):
                ErrorView(error: error) {
                    Task { await self.viewModel.refresh() }
                }
            }
        }
    }

    @ViewBuilder
    private func playlistDestination(_ playlist: Playlist) -> some View {
        let detailViewModel = PlaylistDetailViewModel(playlist: playlist, client: self.viewModel.client)
        if !self.usesLegacyMacOS15UI, #available(macOS 26.0, *) {
            PlaylistDetailView(playlist: playlist, viewModel: detailViewModel)
        } else {
            SimplePlaylistDetailView(playlist: playlist, viewModel: detailViewModel)
        }
    }

    private var contentView: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 20) {
                self.filterChips

                self.libraryGrid
            }
            .padding(.vertical, 20)
            .detailScrollContentInset()
        }
        .topFade(style: .themeOnly)
    }

    private var filterChips: some View {
        HStack(spacing: 8) {
            ForEach(LibraryFilter.allCases) { filter in
                self.filterChip(filter)
            }
            Spacer()
        }
    }

    private func filterChip(_ filter: LibraryFilter) -> some View {
        let isSelected = self.selectedFilter == filter

        return Button {
            withAnimation(.easeInOut(duration: 0.2)) {
                self.selectedFilter = filter
            }
        } label: {
            Text(filter.displayName)
                .windowFont(size: 13, weight: .medium)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background {
                    Capsule()
                        .fill(isSelected ? AnyShapeStyle(.artworkSystemAccent) : AnyShapeStyle(.artwork(.surface, else: .secondary.opacity(0.15))))
                }
                .foregroundStyle(isSelected ? AnyShapeStyle(.artworkOnAccent) : AnyShapeStyle(.primary))
        }
        .buttonStyle(.plain)
    }

    private var filteredItems: [LibraryItem] {
        var uploads: [LibraryItem] { self.viewModel.uploadedSongsPlaylist.map { [.uploadedSongs($0)] } ?? [] }
        var playlists: [LibraryItem] { self.viewModel.playlists.map(LibraryItem.playlist) }
        var albums: [LibraryItem] { self.viewModel.albums.map(LibraryItem.album) }
        var artists: [LibraryItem] { self.viewModel.artists.map(LibraryItem.artist) }
        var podcasts: [LibraryItem] { self.viewModel.podcastShows.map(LibraryItem.podcast) }

        switch self.selectedFilter {
        case .all: return uploads + playlists + albums + artists + podcasts
        case .playlists: return playlists
        case .albums: return albums
        case .uploads: return uploads
        case .artists: return artists
        case .podcasts: return podcasts
        }
    }

    @ViewBuilder
    private var libraryGrid: some View {
        let items = self.filteredItems
        if items.isEmpty {
            VStack(spacing: 12) {
                Image(systemName: self.selectedFilter.icon)
                    .windowFont(.largeTitle)
                    .foregroundStyle(.artworkSecondary)
                Text(self.selectedFilter.emptyTitle)
                    .windowFont(.headline)
                    .foregroundStyle(.artworkSecondary)
                Text(self.selectedFilter.emptyMessage)
                    .windowFont(.subheadline)
                    .foregroundStyle(.artworkTertiary)
                    .multilineTextAlignment(.center)
            }
            .padding(.vertical, 40)
            .frame(maxWidth: .infinity)
        } else {
            LazyVGrid(columns: [
                GridItem(.adaptive(minimum: self.libraryItemSize, maximum: self.scale.scaled(200)), spacing: self.libraryItemSpacing),
            ], spacing: 24) {
                ForEach(items) { item in
                    self.card(item)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func card(_ item: LibraryItem) -> some View {
        let isArtist = if case .artist = item {
            true
        } else {
            false
        }
        let shape = isArtist ? AnyShape(Circle()) : AnyShape(.rect(cornerRadius: 8))
        return Button {
            self.navigationPath.append(item.navigationValue)
        } label: {
            VStack(alignment: isArtist ? .center : .leading, spacing: 8) {
                CachedAsyncImage(url: item.thumbnailURL) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    shape.fill(.quaternary)
                        .overlay {
                            Image(systemName: item.placeholderIcon)
                                .windowFont(.largeTitle)
                                .foregroundStyle(.artworkSecondary)
                        }
                }
                .frame(width: self.libraryItemSize, height: self.libraryItemSize)
                .clipShape(shape)
                Text(item.title)
                    .windowFont(size: 13, weight: .medium)
                    .lineLimit(2)
                    .multilineTextAlignment(isArtist ? .center : .leading)
                    .frame(width: self.libraryItemSize, alignment: isArtist ? .top : .topLeading)
                if let subtitle = item.subtitle {
                    Text(subtitle)
                        .windowFont(size: 11)
                        .foregroundStyle(.artworkSecondary)
                        .lineLimit(1)
                        .frame(width: self.libraryItemSize, alignment: isArtist ? .center : .leading)
                }
            }
            .frame(width: self.libraryItemSize, height: self.libraryItemCardHeight, alignment: isArtist ? .top : .topLeading)
        }
        .buttonStyle(.plain)
        .contextMenu { self.cardMenu(item) }
    }

    @ViewBuilder
    private func cardMenu(_ item: LibraryItem) -> some View {
        if let menuItem = item.menuItem {
            ItemContextMenu(item: menuItem, client: self.viewModel.client, navigate: { self.navigationPath.append($0) })
        }
        if case let .playlist(playlist) = item, playlist.canDelete {
            Divider()
            Button(role: .destructive) {
                SongActionsHelper.confirmDeletePlaylist(playlist, client: self.viewModel.client, playerService: self.playerService)
            } label: {
                Label(String(localized: "Delete Playlist…"), systemImage: "trash")
            }
        }
    }
}

#Preview {
    let authService = AuthService()
    let client = YTMusicClient(authService: authService, webKitManager: .shared)
    LibraryView(viewModel: LibraryViewModel(client: client))
        .environment(PlayerService())
        .environment(FavoritesManager.shared)
}
