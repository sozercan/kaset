import SwiftUI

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
        case let .discography(destination):
            ArtistDiscographyView(viewModel: PagedViewModel(discography: destination, client: self.client))
        case let .artistEpisodes(destination):
            ArtistEpisodesListView(viewModel: PagedViewModel(episodes: destination, client: self.client))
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
