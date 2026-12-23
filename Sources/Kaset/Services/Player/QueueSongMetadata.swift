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
        let carried = song.feedbackTokens
        return Song(
            id: song.id,
            title: song.title,
            artists: artists,
            album: album,
            duration: song.duration,
            thumbnailURL: thumbnailURL,
            videoId: song.videoId,
            isPlayable: song.isPlayable,
            videoAvailability: song.videoAvailability,
            musicVideoType: song.musicVideoType,
            likeStatus: song.likeStatus,
            libraryMembership: song.libraryMembership,
            feedbackTokens: carried,
            isExplicit: song.isExplicit,
            playlistSetVideoId: song.playlistSetVideoId,
            audioTrackVideoId: song.audioTrackVideoId,
            videoCounterpartId: song.videoCounterpartId
        )
    }
}

extension QueueSongMetadata {
    static func needsEnrichment(_ song: Song) -> Bool {
        !self.hasResolvedArtists(song) || !self.hasResolvedTitle(song) || song.thumbnailURL == nil
    }

    static func merging(current: Song, response: Song, includesAccountMetadata: Bool) -> Song {
        Song(
            id: current.id,
            title: self.hasResolvedTitle(current) ? current.title : response.title,
            artists: self.hasResolvedArtists(current) ? current.artists : response.artists,
            album: current.album ?? response.album,
            duration: current.duration ?? response.duration,
            thumbnailURL: current.thumbnailURL ?? response.thumbnailURL,
            videoId: current.videoId,
            isPlayable: includesAccountMetadata ? response.isPlayable : current.isPlayable,
            videoAvailability: current.videoAvailability.resolved(or: response.videoAvailability),
            musicVideoType: current.musicVideoType ?? response.musicVideoType,
            likeStatus: includesAccountMetadata ? current.likeStatus ?? response.likeStatus : current.likeStatus,
            libraryMembership: includesAccountMetadata ? current.libraryMembership.resolved(or: response.libraryMembership) : current.libraryMembership,
            feedbackTokens: includesAccountMetadata ? current.feedbackTokens ?? response.feedbackTokens : current.feedbackTokens,
            isExplicit: current.isExplicit || response.isExplicit,
            playlistSetVideoId: current.playlistSetVideoId ?? response.playlistSetVideoId,
            audioTrackVideoId: current.audioTrackVideoId ?? response.audioTrackVideoId,
            videoCounterpartId: current.videoCounterpartId ?? response.videoCounterpartId
        )
    }

    private static func hasResolvedArtists(_ song: Song) -> Bool {
        self.isResolved(song.artists)
    }

    private static func isResolved(_ credits: [Credit]) -> Bool {
        credits.contains { !$0.name.isEmpty && $0.name != "Unknown Artist" }
    }

    private static func hasResolvedTitle(_ song: Song) -> Bool {
        !song.title.isEmpty && song.title != "Loading..."
    }
}

extension QueueSongMetadata {
    static func resolvedArtists(existing: [Credit], fetched: [Credit]) -> [Credit] {
        guard !fetched.isEmpty else { return existing }
        if fetched.linked != nil {
            return fetched
        }
        return self.isResolved(existing) ? existing : fetched
    }

    static func mergingFetched(_ fetched: Song, into track: Song, likeStatus: LikeStatus?, includesLibrary: Bool) -> Song {
        Song(
            id: track.id,
            title: track.title == "Loading..." ? fetched.title : track.title,
            artists: self.resolvedArtists(existing: track.artists, fetched: fetched.artists),
            album: fetched.album ?? track.album,
            duration: fetched.duration ?? track.duration,
            thumbnailURL: fetched.thumbnailURL ?? track.thumbnailURL,
            videoId: track.videoId,
            isPlayable: fetched.isPlayable,
            videoAvailability: fetched.videoAvailability.resolved(or: track.videoAvailability),
            musicVideoType: fetched.musicVideoType ?? track.musicVideoType,
            likeStatus: likeStatus,
            libraryMembership: includesLibrary ? fetched.libraryMembership : track.libraryMembership,
            feedbackTokens: includesLibrary ? fetched.feedbackTokens : track.feedbackTokens,
            isExplicit: fetched.isExplicit,
            playlistSetVideoId: track.playlistSetVideoId ?? fetched.playlistSetVideoId,
            audioTrackVideoId: fetched.audioTrackVideoId ?? track.audioTrackVideoId,
            videoCounterpartId: fetched.videoCounterpartId ?? track.videoCounterpartId
        )
    }

    static func strippingAccountMetadata(_ song: Song) -> Song {
        var stripped = song
        stripped.likeStatus = nil
        stripped.libraryMembership = .unknown
        stripped.feedbackTokens = nil
        return stripped
    }
}
