import SwiftUI

struct PodcastEpisodeList: View {
    let episodes: [PodcastEpisode]
    var limit = Int.max
    @Environment(PlayerService.self) private var playerService

    var body: some View {
        ForEach(Array(self.episodes.prefix(self.limit).enumerated()), id: \.element.id) { index, episode in
            PodcastEpisodeRow(episode: episode) { self.play(at: index) }
                .contextMenu {
                    EpisodeContextMenu(episode: episode, play: { self.play(at: index) }, showsViewPodcast: false)
                }
            ArtworkDivider()
        }
    }

    private func play(at index: Int) {
        let songs = self.episodes.map(\.playbackSong)
        Task { await self.playerService.playQueue(songs, startingAt: index) }
    }
}
