import SwiftUI

struct SearchView: View {
    @State private var viewModel: SearchViewModel
    @Binding var focusTrigger: Bool
    @Binding var path: NavigationPath
    @Environment(PlayerService.self) private var playerService
    @FocusState private var isSearchFieldFocused: Bool
    @State private var networkMonitor = NetworkMonitor.shared

    init(viewModel: SearchViewModel, focusTrigger: Binding<Bool>, path: Binding<NavigationPath>) {
        self._viewModel = State(initialValue: viewModel)
        self._focusTrigger = focusTrigger
        self._path = path
    }

    var body: some View {
        MusicRootStack(title: "Search", client: self.viewModel.client, path: self.$path) { navigate in
            VStack(spacing: 0) {
                SearchBar(viewModel: self.viewModel, isFocused: self.$isSearchFieldFocused)
                    .zIndex(1)
                ArtworkDivider()
                self.content(navigate: navigate)
            }
        }
        .onAppear { self.isSearchFieldFocused = true }
        .onChange(of: self.focusTrigger) { _, newValue in
            if newValue {
                self.isSearchFieldFocused = true
                self.focusTrigger = false
            }
        }
    }

    @ViewBuilder
    private func content(navigate: @escaping ContextMenuNavigate) -> some View {
        if !self.networkMonitor.isConnected {
            ErrorView.offline { self.viewModel.search() }
        } else {
            switch self.viewModel.loadingState {
            case .idle:
                let prompt = self.viewModel.query.isEmpty ? String(localized: "Search for your favorite music") : String(localized: "Press Enter to search")
                Self.placeholder(prompt, detail: String(localized: "Find songs, albums, artists, and playlists"))
            case .loading:
                LoadingView(String(localized: "Searching..."))
            case .loaded, .loadingMore:
                if self.viewModel.filteredItems.isEmpty {
                    Self.placeholder(String(localized: "No results found"), detail: String(localized: "Try searching for something else"))
                } else {
                    self.results(navigate: navigate)
                }
            case let .error(error):
                ErrorView(error: error) { self.viewModel.search() }
            }
        }
    }

    private static func placeholder(_ title: String, detail: String) -> some View {
        VStack(spacing: 16) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 48))
                .foregroundStyle(.artworkTertiary)
            Text(title)
                .font(.title3)
                .foregroundStyle(.artworkSecondary)
            Text(detail)
                .font(.subheadline)
                .foregroundStyle(.artworkTertiary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func results(navigate: @escaping ContextMenuNavigate) -> some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(Array(self.viewModel.filteredItems.enumerated()), id: \.element.id) { index, item in
                    SearchResultRow(item: item, index: index, client: self.viewModel.client, navigate: navigate) {
                        self.open(item, navigate: navigate)
                    }
                    ArtworkDivider()
                        .padding(.leading, 72)
                }
                if self.viewModel.hasMoreResults {
                    self.loadMore
                }
            }
            .padding(.vertical, 8)
        }
        .topFade(style: .themeOnly)
    }

    @ViewBuilder
    private var loadMore: some View {
        if self.viewModel.loadingState == .loadingMore {
            HStack {
                ProgressView().controlSize(.small)
                Text("Loading more...", comment: "Shown while loading more search results")
                    .font(.subheadline)
                    .foregroundStyle(.artworkSecondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
        } else {
            Button {
                Task { await self.viewModel.loadMore() }
            } label: {
                Text("Load More", comment: "Button to load more search results")
                    .font(.subheadline)
                    .foregroundStyle(.artworkSecondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
            }
            .buttonStyle(.plain)
            .task { await self.viewModel.loadMore() }
        }
    }

    private func open(_ item: SearchResultItem, navigate: ContextMenuNavigate) {
        switch item {
        case let .song(song), let .video(song):
            Task { await self.playerService.playWithRadio(song: song) }
        case let .artist(artist), let .profile(artist):
            navigate(.artist(artist))
        case let .album(album), let .audiobook(album):
            navigate(.album(album))
        case let .playlist(playlist):
            navigate(.playlist(playlist))
        case let .podcastShow(show):
            navigate(.podcast(show))
        case let .podcastEpisode(episode):
            Task { await self.playerService.play(song: episode.playbackSong) }
        }
    }
}
