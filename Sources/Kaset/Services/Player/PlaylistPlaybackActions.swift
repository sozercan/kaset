import Foundation

@MainActor
enum PlaylistPlaybackActions {
    struct LoadedQueue {
        let token: UUID
        let tracks: [Song]
        let shuffled: Bool
        var isRetry = false
    }

    private struct ContinuationContext {
        var continuationToken: String?
        let loadToken: UUID
        let playlist: Playlist
        let requiresAuth: Bool
        let client: any YTMusicClientProtocol
        var seenTokens: Set<String> = []
        var deliveredOnPage: [Song] = []
        var isRetry = false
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
                client: client
            ), player: playerService)
        }
    }

    @discardableResult
    static func shuffleLoadedPlaylist(
        _ viewModel: PlaylistDetailViewModel,
        playerService: PlayerService,
        playableTracks: @escaping @MainActor (PlaylistDetail) -> [Song]
    ) -> Task<Void, Never> {
        let initial = viewModel.playlistDetail.map(playableTracks)?.shuffled() ?? []
        let hasMore = viewModel.needsQueueContinuation
        let intent = playerService.beginMusicPlaybackIntent()
        return Task {
            guard let installed = playerService.queueLoader.installQueue(
                initial, startingAt: 0, deferringSmartShuffleFill: hasMore, intent: intent
            ) else { return }
            playerService.playbackQueue.excludesSuggestions = true
            guard let token = await playerService.queueLoader.startInstalledQueue(installed) else { return }
            let queue = LoadedQueue(token: token, tracks: initial, shuffled: true)
            await self.completePlaylist(viewModel, player: playerService, queue: queue, prepare: playableTracks)
        }
    }

    static func completePlaylist(
        _ model: PlaylistDetailViewModel, player: PlayerService, queue: LoadedQueue,
        prepare: @escaping @MainActor (PlaylistDetail) -> [Song]
    ) async {
        let (token, shuffled) = (queue.token, queue.shuffled)
        let mixUpcoming = shuffled && !queue.isRetry
        let started = mixUpcoming ? player.queueEntries.map(\.id) : []
        if queue.isRetry, model.paginationInterrupted || model.loadingState != .loaded {
            await model.load(forceRefresh: true)
            guard player.queueLoader.isCurrentQueueLoad(token) else { return }
        }
        await model.loadAllRemaining()
        await model.waitForTrackRemovalToFinish()
        guard player.queueLoader.isCurrentQueueLoad(token) else { return }
        let detail = model.playlistDetail
        let remaining = self.remainingTracks(after: queue.tracks, in: detail.map(prepare) ?? [])
        let canShuffle = mixUpcoming && !remaining.isEmpty && player.queueEntries.map(\.id) == started
        player.queueLoader.appendOriginalTracks(remaining, shuffleAdditions: shuffled || player.shuffleEnabled)
        if canShuffle {
            player.queueEditor.commit(recordingUndo: false) { $0.shuffleUpcoming() }
        }
        if model.needsQueueContinuation || detail == nil || model.loadingState != .loaded {
            let retry = LoadedQueue(token: token, tracks: queue.tracks + remaining, shuffled: shuffled, isRetry: true)
            player.queueLoader.failedToLoadPage(token) { player in
                await self.completePlaylist(model, player: player, queue: retry, prepare: prepare)
            }
        } else {
            await player.queueLoader.endQueueLoading(token, reshuffling: !shuffled && !queue.isRetry)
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

    private static func appendContinuations(_ context: ContinuationContext, player: PlayerService) async {
        var page = context
        while let current = page.continuationToken, !Task.isCancelled {
            do {
                let response = try await page.client.getPlaylistContinuation(token: current, requiresAuth: page.requiresAuth, forceRefresh: page.isRetry)
                guard player.queueLoader.isCurrentQueueLoad(page.loadToken), !Task.isCancelled else { break }
                let songs = self.playableSongsWithPlaylistArtwork(response.tracks, playlist: page.playlist)
                let additions = page.deliveredOnPage.isEmpty ? songs : self.remainingTracks(after: page.deliveredOnPage, in: songs)
                player.queueLoader.appendOriginalTracks(additions, shuffleAdditions: player.shuffleEnabled)
                page.seenTokens.insert(current)
                if let next = response.continuationToken, page.seenTokens.contains(next) {
                    page.deliveredOnPage.append(contentsOf: additions)
                    self.offerRetry(page, player: player)
                    return
                }
                guard !response.tracks.isEmpty else { break }
                page.deliveredOnPage = []
                page.continuationToken = response.continuationToken
            } catch is CancellationError {
                break
            } catch {
                self.offerRetry(page, player: player)
                return
            }
        }
        await player.queueLoader.endQueueLoading(page.loadToken, reshuffling: !page.isRetry)
    }

    private static func offerRetry(_ page: ContinuationContext, player: PlayerService) {
        player.queueLoader.failedToLoadPage(page.loadToken) { player in
            var retry = page
            retry.isRetry = true
            await self.appendContinuations(retry, player: player)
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
