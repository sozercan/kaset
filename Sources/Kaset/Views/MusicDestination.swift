import SwiftUI

enum MusicDestination: Hashable {
    case collection(TrackCollection)
    case artist(Artist)
    case link(BrowseLink)
    case topSongs(TopSongsDestination)
    case podcast(PodcastShow)
    case seeAll(ArtistSeeAllDestination)

    static func album(_ album: Album) -> Self {
        .collection(.album(album))
    }

    static func playlist(_ playlist: Playlist) -> Self {
        .collection(.playlist(playlist))
    }
}

struct MusicDestinationView: View {
    let destination: MusicDestination
    let client: any YTMusicClientProtocol
    @Environment(\.libraryViewModel) private var libraryViewModel

    var body: some View {
        switch self.destination {
        case let .collection(collection):
            PlaylistDetailScreen(viewModel: PlaylistDetailViewModel(collection: collection, client: self.client))
        case let .artist(artist):
            ArtistDetailView(
                artist: artist,
                viewModel: ArtistDetailViewModel(artist: artist, client: self.client, libraryViewModel: self.libraryViewModel)
            )
        case let .link(link):
            BrowseLinkView(link: link, client: self.client)
        case let .topSongs(topSongs):
            TopSongsView(viewModel: PagedViewModel(topSongs: topSongs, client: self.client))
        case let .podcast(show):
            PodcastShowView(show: show, client: self.client)
        case let .seeAll(seeAll):
            self.seeAll(seeAll)
        }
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

struct PlaylistDetailScreen: View {
    let viewModel: PlaylistDetailViewModel
    @Environment(\.usesLegacyMacOS15UI) private var usesLegacyMacOS15UI

    var body: some View {
        if !self.usesLegacyMacOS15UI, #available(macOS 26.0, *) {
            PlaylistDetailView(viewModel: self.viewModel)
        } else {
            SimplePlaylistDetailView(viewModel: self.viewModel)
        }
    }
}
