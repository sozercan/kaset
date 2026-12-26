import Foundation

@MainActor
enum AlbumPlaybackActions {
    @discardableResult
    static func addAlbumToQueueNext(_ album: Album, client: any YTMusicClientProtocol, playerService: PlayerService) -> Task<Void, Never> {
        self.enqueue(album, client: client, playerService: playerService) { playerService.queueEditor.insertNextInQueue($0) }
    }

    @discardableResult
    static func addAlbumToQueueLast(_ album: Album, client: any YTMusicClientProtocol, playerService: PlayerService) -> Task<Void, Never> {
        self.enqueue(album, client: client, playerService: playerService) { playerService.appendToQueue($0) }
    }

    @discardableResult
    static func playAlbum(
        _ album: Album,
        client: any YTMusicClientProtocol,
        playerService: PlayerService,
        onStart: (@MainActor (Bool) -> Void)? = nil
    ) -> Task<Void, Never> {
        let intent = playerService.beginMusicPlaybackIntent()
        return Task {
            guard let response = try? await client.getCollection(.album(album.id)), playerService.acceptsMusicPlaybackIntent(intent) else {
                onStart?(false)
                return
            }
            let tracks = response.detail.tracks
            let songs = QueueSongMetadata.albumSongs(tracks, album: album, purpose: .playback(trackCount: tracks.count))
            guard let startIndex = songs.firstIndex(where: \.isPlayable) else {
                onStart?(false)
                return
            }
            await playerService.playQueue(songs, startingAt: startIndex, deferringSmartShuffleFill: false, intent: intent)
            onStart?(true)
        }
    }

    private static func enqueue(
        _ album: Album,
        client: any YTMusicClientProtocol,
        playerService: PlayerService,
        apply: @escaping @MainActor ([Song]) -> Void
    ) -> Task<Void, Never> {
        let context = playerService.queueContext
        return Task {
            guard let response = try? await client.getCollection(.album(album.id)) else { return }
            let songs = QueueSongMetadata.albumSongs(response.detail.tracks, album: album, purpose: .queue)
            guard !songs.isEmpty, playerService.queueLoader.isCurrentQueueLoad(context) else { return }
            apply(songs)
        }
    }
}
