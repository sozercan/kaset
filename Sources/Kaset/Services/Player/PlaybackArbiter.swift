import Foundation
import Observation

@MainActor
@Observable
final class PlaybackArbiter {
    private(set) var activeSource: AppSource = .music

    private let playerService: PlayerService
    private let youtubePlayerService: YouTubePlayerService

    init(playerService: PlayerService, youtubePlayerService: YouTubePlayerService) {
        self.playerService = playerService
        self.youtubePlayerService = youtubePlayerService

        youtubePlayerService.playbackWillStart = { [weak self] in
            self?.videoWillStartPlaying()
        }
    }

    func videoWillStartPlaying() {
        self.activeSource = .video
        let intent = self.playerService.beginMusicPlaybackIntent()
        let hasActiveOrPendingMusic = self.playerService.isPlaying
            || self.playerService.state == .loading
            || self.playerService.state == .buffering
            || self.playerService.pendingPlayVideoId != nil
        guard hasActiveOrPendingMusic else { return }
        Task {
            guard self.playerService.acceptsMusicPlaybackIntent(intent) else { return }
            await self.playerService.pause()
        }
    }

    func musicDidStartPlaying() {
        guard self.activeSource != .music else { return }
        self.activeSource = .music

        guard self.youtubePlayerService.isPlaying else { return }
        self.youtubePlayerService.pause()
    }

    var routesMediaKeysToVideo: Bool {
        self.activeSource == .video && self.youtubePlayerService.currentVideo != nil
    }
}
