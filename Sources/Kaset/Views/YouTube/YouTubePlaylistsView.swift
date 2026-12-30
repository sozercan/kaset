import SwiftUI

struct YouTubePlaylistsView: View {
    @Environment(\.mainWindowScale) private var scale
    let loader: YouTubeLoader<[YouTubePlaylist]>

    var body: some View {
        YouTubeLoaderView(
            loader: self.loader,
            empty: YouTubeEmptyState(
                title: String(localized: "No playlists"),
                systemImage: "list.and.film",
                description: Text("Playlists you create or save appear here.", comment: "Empty YouTube playlists description")
            ),
            isEmpty: \.isEmpty
        ) { playlists in
            ScrollView {
                LazyVGrid(columns: YouTubeVideoGrid.columns(for: self.scale), spacing: self.scale.scaled(20)) {
                    ForEach(playlists) { playlist in
                        NavigationLink(value: YouTubeRoute.playlist(playlistId: playlist.playlistId)) {
                            YouTubePlaylistCard(playlist: playlist)
                        }
                        .buttonStyle(.interactiveCard)
                    }
                }
                .padding(.vertical, 20)
                .detailScrollContentInset()
            }
            .topFade(style: .themeOnly)
        }
        .navigationTitle(Text("Playlists", comment: "YouTube playlists title"))
    }
}
