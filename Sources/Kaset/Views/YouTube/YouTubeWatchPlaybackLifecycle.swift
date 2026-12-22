@MainActor
enum YouTubeWatchPlaybackLifecycle {
    static func openLink(
        _ request: YouTubePlayerService.WatchRequest,
        player: YouTubePlayerService,
        usesCookieFreeDataStore: Bool
    ) {
        guard let current = player.currentVideo, current.videoId == request.video.videoId else {
            if let startAt = request.startAt {
                player.play(video: request.video, usesCookieFreeDataStore: usesCookieFreeDataStore, startAt: startAt)
            }
            return
        }
        if let startAt = request.startAt {
            if player.isShowingAd || player.isPlaybackLoading {
                let data = WatchNextData(related: player.upNext, chapters: player.options.chapters)
                player.play(video: current, usesCookieFreeDataStore: usesCookieFreeDataStore, startAt: startAt)
                self.synchronizeLoadedData(videoId: current.videoId, player: player, data: data)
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
        video: YouTubeVideo,
        player: YouTubePlayerService,
        usesCookieFreeDataStore: Bool,
        startAt: Double? = nil,
        data: WatchNextData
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
        player.setUpNext(data.related)
        player.options.setChapters(data.chapters)
        player.activeInlineVideoId = video.videoId
    }

    static func synchronizeLoadedData(
        videoId: String,
        player: YouTubePlayerService,
        data: WatchNextData
    ) {
        guard player.currentVideo?.videoId == videoId else { return }
        player.setUpNext(data.related)
        player.options.setChapters(data.chapters)
    }
}
