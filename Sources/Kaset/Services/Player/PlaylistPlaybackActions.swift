import Foundation

@MainActor
enum PlaylistPlaybackActions {
    struct ContinuationContext {
        let continuationToken: String?
        let loadToken: UUID
        let playlist: Playlist
        let requiresAuth: Bool
        let client: any YTMusicClientProtocol
        let playerService: PlayerService
    }

    @discardableResult
    static func playPlaylist(
        _ playlist: Playlist,
        client: any YTMusicClientProtocol,
        playerService: PlayerService,
        onStart: (@MainActor (Bool) -> Void)? = nil
    ) -> Task<Void, Never> {
        let intent = playerService.beginMusicPlaybackIntent()
        return Task {
            guard let response = try? await client.getPlaylist(id: playlist.id), playerService.acceptsMusicPlaybackIntent(intent) else {
                onStart?(false)
                return
            }
            var tracks = response.detail.tracks
            let isRadio = self.isRadioPlaylist(playlist.id)
            if isRadio, let allTracks = try? await client.getPlaylistAllTracks(playlistId: playlist.id),
               allTracks.count >= tracks.count, !allTracks.isEmpty
            {
                tracks = self.tracksForPlaylistPlayback(browseTracks: tracks, queueTracks: allTracks)
            }
            let songs = self.playableSongsWithPlaylistArtwork(tracks, playlist: playlist)
            guard playerService.acceptsMusicPlaybackIntent(intent), !songs.isEmpty else {
                onStart?(false)
                return
            }
            let continuation = isRadio ? nil : response.continuationToken
            let token = await playerService.playQueue(
                songs, startingAt: 0, deferringSmartShuffleFill: continuation != nil, intent: intent
            )
            onStart?(true)
            guard let continuation, let token else { return }
            await self.appendContinuations(ContinuationContext(
                continuationToken: continuation, loadToken: token, playlist: playlist,
                requiresAuth: response.detail.requiresPersonalAccountForContinuations,
                client: client, playerService: playerService
            ))
            await playerService.queueLoader.endQueueLoading(token)
        }
    }

    @discardableResult
    static func shuffleLoadedPlaylist(
        _ viewModel: PlaylistDetailViewModel,
        playerService: PlayerService,
        playableTracks: @escaping @MainActor (PlaylistDetail) -> [Song]
    ) -> Task<Void, Never> {
        let initial = viewModel.playlistDetail.map(playableTracks)?.shuffled() ?? []
        let hasMore = viewModel.hasMore
        let intent = playerService.beginMusicPlaybackIntent()
        return Task {
            guard let installed = playerService.queueLoader.installQueue(
                initial, startingAt: 0, deferringSmartShuffleFill: hasMore, intent: intent
            ) else { return }
            playerService.playbackQueue.excludesSuggestions = true
            guard let token = await playerService.queueLoader.startInstalledQueue(installed) else { return }
            let started = playerService.queueEntries.map(\.id)
            await viewModel.loadAllRemaining()
            await viewModel.waitForTrackRemovalToFinish()
            guard playerService.queueLoader.isCurrentQueueLoad(token) else { return }
            let all = viewModel.playlistDetail.map(playableTracks) ?? []
            let isQueueUnedited = playerService.queueEntries.map(\.id) == started
            playerService.queueLoader.appendOriginalTracks(self.remainingTracks(after: initial, in: all).shuffled())
            if isQueueUnedited {
                playerService.queueEditor.commit(recordingUndo: false) { $0.shuffleUpcoming() }
            }
            await playerService.queueLoader.endQueueLoading(token, reshuffling: false)
        }
    }

    @discardableResult
    static func playMatches(_ songs: [Song], startingAt index: Int, shuffled: Bool, playerService: PlayerService) -> Task<Void, Never> {
        let intent = playerService.beginMusicPlaybackIntent()
        return Task {
            guard let installed = playerService.queueLoader.installQueue(
                shuffled ? songs.shuffled() : songs, startingAt: shuffled ? 0 : index, deferringSmartShuffleFill: false, intent: intent
            ) else { return }
            playerService.playbackQueue.excludesSuggestions = true
            await playerService.queueLoader.startInstalledQueue(installed)
        }
    }

    static func isRadioPlaylist(_ playlistId: String) -> Bool {
        playlistId.contains("RDCLAK") || playlistId.hasPrefix("RD")
    }

    static func tracksForPlaylistPlayback(browseTracks: [Song], queueTracks: [Song]) -> [Song] {
        let playability = Dictionary(browseTracks.map { ($0.videoId, $0.isPlayable) }, uniquingKeysWith: { _, last in last })
        let audioIDs = Dictionary(
            browseTracks.compactMap { track in track.audioTrackVideoId.map { (track.videoId, $0) } },
            uniquingKeysWith: { _, last in last }
        )
        return queueTracks.map { queueTrack in
            var track = queueTrack
            track.audioTrackVideoId = track.audioTrackVideoId ?? audioIDs[track.videoId]
            guard let isPlayable = playability[track.videoId], isPlayable != track.isPlayable else { return track }
            return self.copy(track, thumbnailURL: track.thumbnailURL, isPlayable: isPlayable)
        }
    }

    static func playableSongsWithPlaylistArtwork(_ songs: [Song], playlist: Playlist) -> [Song] {
        songs.filter(\.isPlayable).map { song in
            self.copy(song, thumbnailURL: song.thumbnailURL ?? playlist.thumbnailURL, isPlayable: true)
        }
    }

    static func remainingTracks(after initialTracks: [Song], in fullTracks: [Song]) -> [Song] {
        var unmatched = Dictionary(initialTracks.map { (self.occurrenceIdentity($0), 1) }, uniquingKeysWith: +)
        return fullTracks.filter { track in
            let identity = self.occurrenceIdentity(track)
            guard let count = unmatched[identity], count > 0 else { return true }
            unmatched[identity] = count - 1
            return false
        }
    }

    static func appendContinuations(_ context: ContinuationContext) async {
        var token = context.continuationToken
        var seenTokens: Set<String> = []
        while let current = token, !Task.isCancelled, seenTokens.insert(current).inserted {
            guard let response = try? await context.client.getPlaylistContinuation(token: current, requiresAuth: context.requiresAuth),
                  !response.tracks.isEmpty,
                  context.playerService.queueLoader.isCurrentQueueLoad(context.loadToken)
            else { return }
            context.playerService.queueLoader.appendOriginalTracks(
                self.playableSongsWithPlaylistArtwork(response.tracks, playlist: context.playlist)
            )
            token = response.continuationToken
        }
    }

    private static func copy(_ song: Song, thumbnailURL: URL?, isPlayable: Bool) -> Song {
        Song(
            id: song.id, title: song.title, artists: song.artists, album: song.album, duration: song.duration,
            thumbnailURL: thumbnailURL, videoId: song.videoId, isPlayable: isPlayable, videoAvailability: song.videoAvailability,
            musicVideoType: song.musicVideoType, likeStatus: song.likeStatus, libraryMembership: song.libraryMembership,
            feedbackTokens: song.feedbackTokens, isExplicit: song.isExplicit,
            playlistSetVideoId: song.playlistSetVideoId, audioTrackVideoId: song.audioTrackVideoId,
            videoCounterpartId: song.videoCounterpartId
        )
    }

    private static func occurrenceIdentity(_ song: Song) -> String {
        if let setVideoId = song.playlistSetVideoId, !setVideoId.isEmpty {
            return "set:\(setVideoId)"
        }
        return "video:\(song.videoId)"
    }
}
