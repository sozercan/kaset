import SwiftUI

struct TopSongsView: View {
    @State private var viewModel: PagedViewModel<Song>
    @Environment(PlayerService.self) private var playerService

    init(viewModel: PagedViewModel<Song>) {
        self._viewModel = State(initialValue: viewModel)
    }

    var body: some View {
        PagedDetailPage(viewModel: self.viewModel, loadingMessage: String(localized: "Loading songs...")) { songs in
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(Array(songs.enumerated()), id: \.offset) { index, song in
                        SongListRow(song: song, density: .regular, client: self.viewModel.client) {
                            Task { await self.playerService.playQueue(songs, startingAt: index) }
                        }
                        if index < songs.count - 1 {
                            ArtworkDivider().padding(.leading, 56)
                        }
                    }
                }
                .padding(.vertical, 16)
                .detailScrollContentInset()
            }
        }
    }
}
