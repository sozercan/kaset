import SwiftUI

struct ArtistDiscographyView: View {
    @Environment(\.mainWindowScale) private var scale
    @State private var viewModel: PagedViewModel<Album>

    init(viewModel: PagedViewModel<Album>) {
        self._viewModel = State(initialValue: viewModel)
    }

    var body: some View {
        PagedDetailPage(viewModel: self.viewModel, loadingMessage: String(localized: "Loading discography...")) { albums in
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: self.scale.scaled(160)), spacing: 16)], spacing: 20) {
                    ForEach(albums) { album in
                        NavigationLink(value: album.detailPlaylist()) {
                            MediaCard(
                                title: album.title,
                                subtitle: album.year,
                                thumbnailURL: album.thumbnailURL,
                                placeholder: "square.stack",
                                size: CGSize(width: 160, height: 160)
                            )
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            AlbumContextMenu(album: album, client: self.viewModel.client)
                        }
                    }
                }
                .padding(24)
            }
        }
    }
}
