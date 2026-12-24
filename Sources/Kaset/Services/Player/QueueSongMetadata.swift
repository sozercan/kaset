import Foundation

enum QueueSongMetadata {
    enum AlbumSongPurpose {
        case queue
        case playback(trackCount: Int)
    }

    static func playableSongs(_ songs: [Song], in collection: TrackCollection) -> [Song] {
        let playable = songs.filter(\.isPlayable)
        if let album = collection.album {
            return self.songsForQueue(playable, fallbackAlbum: album)
        }
        return self.songsForQueue(playable).map { song in
            song.thumbnailURL == nil ? self.copy(song, artists: song.artists, album: song.album, thumbnailURL: collection.thumbnailURL) : song
        }
    }

    static func songsForQueue(
        _ songs: [Song],
        fallbackAlbum: Album? = nil
    ) -> [Song] {
        songs.map { song in
            self.copy(
                song,
                artists: song.artists.isEmpty ? fallbackAlbum?.artists ?? [] : song.artists,
                album: song.album ?? fallbackAlbum,
                thumbnailURL: song.thumbnailURL ?? fallbackAlbum?.thumbnailURL
            )
        }
    }

    static func albumSongs(
        _ songs: [Song],
        album: Album,
        purpose: AlbumSongPurpose
    ) -> [Song] {
        let albumForSong = self.albumForSong(
            album,
            purpose: purpose
        )

        return songs.map { song in
            self.copy(
                song,
                artists: song.artists.isEmpty ? album.artists : song.artists,
                album: albumForSong,
                thumbnailURL: song.thumbnailURL ?? album.thumbnailURL
            )
        }
    }

    private static func albumForSong(
        _ album: Album,
        purpose: AlbumSongPurpose
    ) -> Album {
        var album = album
        if case let .playback(trackCount) = purpose {
            album.trackCount = trackCount
        }
        return album
    }

    private static func copy(
        _ song: Song,
        artists: [Credit],
        album: Album?,
        thumbnailURL: URL?
    ) -> Song {
        var song = song
        song.artists = artists
        song.album = album
        song.thumbnailURL = thumbnailURL
        return song
    }
}

extension QueueSongMetadata {
    static func needsEnrichment(_ song: Song) -> Bool {
        song.artists.isEmpty || song.title == nil || song.thumbnailURL == nil
    }

    static func merging(current: Song, response: Song) -> Song {
        var song = current
        song.title = current.title ?? response.title
        song.artists = current.artists.isEmpty ? response.artists : current.artists
        song.album = current.album ?? response.album
        song.duration = current.duration ?? response.duration
        song.thumbnailURL = current.thumbnailURL ?? response.thumbnailURL
        song.videoAvailability = current.videoAvailability.resolved(or: response.videoAvailability)
        song.musicVideoType = current.musicVideoType ?? response.musicVideoType
        song.isExplicit = current.isExplicit || response.isExplicit
        song.audioTrackVideoId = current.audioTrackVideoId ?? response.audioTrackVideoId
        song.videoCounterpartId = current.videoCounterpartId ?? response.videoCounterpartId
        return song
    }
}

extension QueueSongMetadata {
    static func resolvedArtists(existing: [Credit], fetched: [Credit]) -> [Credit] {
        guard !fetched.isEmpty else { return existing }
        return fetched.linked != nil || existing.isEmpty ? fetched : existing
    }

    static func mergingFetched(_ fetched: Song, into track: Song) -> Song {
        var song = fetched
        song.title = track.title ?? fetched.title
        song.isLive = track.isLive
        song.artists = self.resolvedArtists(existing: track.artists, fetched: fetched.artists)
        song.album = fetched.album ?? track.album
        song.duration = fetched.duration ?? track.duration
        song.thumbnailURL = fetched.thumbnailURL ?? track.thumbnailURL
        song.videoAvailability = fetched.videoAvailability.resolved(or: track.videoAvailability)
        song.musicVideoType = fetched.musicVideoType ?? track.musicVideoType
        song.audioTrackVideoId = fetched.audioTrackVideoId ?? track.audioTrackVideoId
        song.videoCounterpartId = fetched.videoCounterpartId ?? track.videoCounterpartId
        return song
    }
}
