import SwiftUI

struct PlaylistDetailScreen: View {
    let playlist: Playlist
    let viewModel: PlaylistDetailViewModel
    @Environment(\.usesLegacyMacOS15UI) private var usesLegacyMacOS15UI

    var body: some View {
        if !self.usesLegacyMacOS15UI, #available(macOS 26.0, *) {
            PlaylistDetailView(playlist: self.playlist, viewModel: self.viewModel)
        } else {
            SimplePlaylistDetailView(playlist: self.playlist, viewModel: self.viewModel)
        }
    }
}

struct NavigationDestinationsModifier: ViewModifier {
    let client: any YTMusicClientProtocol
    @Environment(\.libraryViewModel) private var libraryViewModel
    @Environment(\.navigationSwipeBackAction) private var swipeBackAction
    @Environment(\.playerBarNavigationAction) private var playerBarNavigationAction

    func body(content: Content) -> some View {
        content
            .navigationDestination(for: Playlist.self) { self.destination(self.playlist($0)) }
            .navigationDestination(for: LibraryPlaylistRoute.self) { self.destination(self.playlist($0.playlist)) }
            .navigationDestination(for: MoodCategory.self) { self.destination(self.mood($0)) }
            .navigationDestination(for: Artist.self) { artist in
                self.destination(ArtistDetailView(
                    artist: artist,
                    viewModel: ArtistDetailViewModel(artist: artist, client: self.client, libraryViewModel: self.libraryViewModel)
                ).visibleMusicPage(.artist(artist)))
            }
            .navigationDestination(for: TopSongsDestination.self) {
                self.destination(TopSongsView(viewModel: PagedViewModel(topSongs: $0, client: self.client)))
            }
            .navigationDestination(for: PodcastShow.self) { self.destination(PodcastShowView(show: $0, client: self.client)) }
            .navigationDestination(for: AllEpisodesRoute.self) { route in
                self.destination(AllEpisodesView(show: route.show, initialEpisodes: route.episodes, continuationToken: route.continuation, client: self.client))
            }
            .navigationDestination(for: ArtistSeeAllDestination.self) { self.destination(self.seeAll($0)) }
    }

    private func destination(_ page: some View) -> some View {
        page
            .environment(\.libraryViewModel, self.libraryViewModel)
            .navigationSwipeBackTarget(self.swipeBackAction)
            .environment(\.playerBarNavigationAction, self.playerBarNavigationAction)
    }

    @ViewBuilder
    private func playlist(_ playlist: Playlist) -> some View {
        if let endpoint = playlist.resolvedMoodCategoryEndpoint {
            self.mood(MoodCategory(browseId: endpoint.browseId, params: endpoint.params, title: playlist.title))
        } else {
            PlaylistDetailScreen(playlist: playlist, viewModel: PlaylistDetailViewModel(playlist: playlist, client: self.client))
        }
    }

    private func mood(_ category: MoodCategory) -> some View {
        MoodCategoryDetailView(viewModel: PagedViewModel(category: category, client: self.client))
    }

    @ViewBuilder
    private func seeAll(_ destination: ArtistSeeAllDestination) -> some View {
        switch destination.endpoint.pageType {
        case .discography: ArtistDiscographyView(viewModel: PagedViewModel(discography: destination, client: self.client))
        case .artist: ArtistEpisodesListView(viewModel: PagedViewModel(episodes: destination, client: self.client))
        case .playlist: EmptyView()
        }
    }
}

extension View {
    func navigationDestinations(client: any YTMusicClientProtocol) -> some View {
        modifier(NavigationDestinationsModifier(client: client))
    }
}
