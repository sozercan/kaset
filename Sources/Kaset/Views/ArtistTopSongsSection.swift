import SwiftUI

struct ArtistTopSongsSection: View {
    let detail: ArtistDetail
    let viewModel: ArtistDetailViewModel
    @Environment(PlayerService.self) private var playerService

    private var title: String {
        self.detail.songsSectionTitle ?? String(localized: "Top songs")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            self.header
            let songs = self.viewModel.displayedSongs
            VStack(spacing: 0) {
                ForEach(Array(songs.enumerated()), id: \.offset) { index, song in
                    SongListRow(song: song, density: .compact, client: self.viewModel.client) {
                        self.play(song, at: index)
                    }
                    if index < songs.count - 1 {
                        ArtworkDivider().padding(.leading, 44)
                    }
                }
            }
        }
    }

    private var header: some View {
        HStack {
            Text(self.title)
                .font(.title2)
                .fontWeight(.bold)
            Spacer()
            if self.viewModel.hasMoreSongs {
                NavigationLink(value: MusicDestination.topSongs(TopSongsDestination(
                    artistId: self.detail.id,
                    artistName: self.detail.name,
                    title: self.title,
                    songs: self.detail.songs,
                    songsBrowseId: self.detail.songsBrowseId,
                    songsParams: self.detail.songsParams
                ))) {
                    Text(String(localized: "See all")).font(.subheadline)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.artworkSystemAccent)
            }
        }
    }

    private func play(_ song: Song, at index: Int) {
        let intent = self.playerService.beginMusicPlaybackIntent()
        Task {
            let all = await self.viewModel.getAllSongs()
            guard self.playerService.acceptsMusicPlaybackIntent(intent) else { return }
            let start = all[safe: index]?.videoId == song.videoId ? index : all.firstIndex { $0.videoId == song.videoId } ?? 0
            await self.playerService.playQueue(all, startingAt: start, deferringSmartShuffleFill: false, intent: intent)
        }
    }
}
