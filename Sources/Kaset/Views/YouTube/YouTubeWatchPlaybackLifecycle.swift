@MainActor
enum YouTubeWatchPlaybackLifecycle {
    static func openLink(
        _ request: YouTubePlayerService.WatchRequest,
        player: YouTubePlayerService,
        usesCookieFreeDataStore: Bool
    ) {
        guard let current = player.currentVideo, current.videoId == request.videoId else {
            if let startAt = request.startAt {
                player.play(video: .init(videoId: request.videoId), usesCookieFreeDataStore: usesCookieFreeDataStore, startAt: startAt)
            }
            return
        }
        if let startAt = request.startAt {
            if player.isShowingAd || player.isPlaybackLoading {
                player.play(video: current, usesCookieFreeDataStore: usesCookieFreeDataStore, startAt: startAt)
                return
            }
            player.seek(to: startAt)
            guard player.playback.resumePoint != nil else { return }
        }
        if !player.isPlaying, !player.isPlaybackLoading {
            player.resume()
        }
    }

    static func presentSurface(
        video: YouTubePlayingVideo,
        player: YouTubePlayerService,
        usesCookieFreeDataStore: Bool,
        startAt: Double? = nil,
        data: WatchNextData?
    ) {
        if player.currentVideo?.videoId == video.videoId {
            if player.surfaceLocation == .floating {
                player.dockInline()
            }
        } else {
            player.play(
                video: video,
                usesCookieFreeDataStore: usesCookieFreeDataStore,
                startAt: startAt
            )
        }
        self.synchronizeLoadedData(videoId: video.videoId, player: player, data: data)
        player.activeInlineVideo = video
    }

    static func synchronizeLoadedData(
        videoId: String,
        player: YouTubePlayerService,
        data: WatchNextData?
    ) {
        guard let data, player.currentVideo?.videoId == videoId else { return }
        player.playback.learn(from: data)
        player.setUpNext(data.related)
        player.options.setChapters(data.chapters)
    }
}
