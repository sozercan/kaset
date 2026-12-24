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
            guard let response = try? await client.getCollection(.playlist(playlist.id)), playerService.acceptsMusicPlaybackIntent(intent) else {
                onStart?(false)
                return
            }
            var tracks = response.detail.tracks
            let isRadio = playlist.id.isRadio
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
                requiresAuth: response.detail.collection.requiresPersonalAccountForContinuations,
                client: client, playerService: playerService
            ))
            await playerService.queueLoader.endQueueLoading(token)
        }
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
            track.isPlayable = isPlayable
            return track
        }
    }

    static func playableSongsWithPlaylistArtwork(_ songs: [Song], playlist: Playlist) -> [Song] {
        songs.filter(\.isPlayable).map { song in
            var song = song
            song.thumbnailURL = song.thumbnailURL ?? playlist.thumbnailURL
            return song
        }
    }

    static func appendContinuations(_ context: ContinuationContext) async {
        var token = context.continuationToken
        while let current = token, !Task.isCancelled {
            guard let response = try? await context.client.getPlaylistContinuation(token: current, requiresAuth: context.requiresAuth),
                  !response.entries.isEmpty,
                  context.playerService.queueLoader.isCurrentQueueLoad(context.loadToken)
            else { return }
            context.playerService.queueLoader.appendOriginalTracks(
                self.playableSongsWithPlaylistArtwork(response.entries.map(\.song), playlist: context.playlist)
            )
            token = response.continuationToken
        }
    }
}
