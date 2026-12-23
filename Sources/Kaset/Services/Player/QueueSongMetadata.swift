import Foundation

enum QueueSongMetadata {
    enum AlbumSongPurpose {
        case queue
        case playback(trackCount: Int)
    }

    static func cleanedArtistPreservingMetadata(_ artist: Artist) -> Artist? {
        var cleanName = artist.name

        if cleanName == "Album" {
            return nil
        }

        if cleanName.hasPrefix("Album, ") {
            cleanName = String(cleanName.dropFirst(7))
        }

        return Artist(
            id: artist.id,
            name: cleanName,
            thumbnailURL: artist.thumbnailURL,
            subtitle: artist.subtitle,
            profileKind: artist.profileKind
        )
    }

    static func playableSongs(_ songs: [Song], in collection: TrackCollection) -> [Song] {
        let playable = songs.filter(\.isPlayable)
        if let album = collection.album {
            return self.songsForQueue(playable, fallbackArtist: album.artists.first?.name, fallbackAlbum: album)
        }
        return self.songsForQueue(playable).map { song in
            song.thumbnailURL == nil ? self.copy(song, artists: song.artists, album: song.album, thumbnailURL: collection.thumbnailURL) : song
        }
    }

    static func songsForQueue(
        _ songs: [Song],
        fallbackArtist: String? = nil,
        fallbackAlbum: Album? = nil
    ) -> [Song] {
        songs.map { song in
            let artists = self.queueArtists(for: song, fallbackArtist: fallbackArtist)
            return self.copy(
                song,
                artists: artists,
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
        let cleanAlbumArtists = album.artists.compactMap(Self.cleanedArtistPreservingMetadata)
        let albumForSong = self.albumForSong(
            album,
            artists: cleanAlbumArtists,
            purpose: purpose
        )

        return songs.map { song in
            let baseArtists = !song.artists.isEmpty ? song.artists : cleanAlbumArtists
            let effectiveArtists = baseArtists.compactMap(Self.cleanedArtistPreservingMetadata)
            let artists = effectiveArtists.isEmpty ? cleanAlbumArtists : effectiveArtists

            return self.copy(
                song,
                artists: artists,
                album: albumForSong,
                thumbnailURL: song.thumbnailURL ?? album.thumbnailURL
            )
        }
    }

    private static func queueArtists(for song: Song, fallbackArtist: String?) -> [Artist] {
        var cleanedArtists = song.artists.compactMap(Self.cleanedArtistPreservingMetadata)
        if cleanedArtists.isEmpty,
           let fallbackArtist = self.cleanedFallbackArtistName(fallbackArtist)
        {
            cleanedArtists = [Artist(id: "unknown", name: fallbackArtist)]
        }
        return cleanedArtists
    }

    private static func cleanedFallbackArtistName(_ fallbackArtist: String?) -> String? {
        guard var cleanFallback = fallbackArtist?.trimmingCharacters(in: .whitespacesAndNewlines),
              !cleanFallback.isEmpty
        else { return nil }

        if cleanFallback == "Album" {
            return "Unknown Artist"
        }

        if cleanFallback.hasPrefix("Album, ") {
            cleanFallback = String(cleanFallback.dropFirst(7))
        }

        if cleanFallback.contains("Album,") {
            let parts = cleanFallback.split(separator: ",", maxSplits: 1)
            if parts.count > 1 {
                cleanFallback = String(parts[1]).trimmingCharacters(in: .whitespaces)
            }
        }

        return cleanFallback.isEmpty ? nil : cleanFallback
    }

    private static func albumForSong(
        _ album: Album,
        artists: [Artist],
        purpose: AlbumSongPurpose
    ) -> Album {
        switch purpose {
        case .queue:
            Album(
                id: album.id,
                title: album.title,
                artists: artists,
                thumbnailURL: album.thumbnailURL,
                year: nil,
                trackCount: album.trackCount
            )
        case let .playback(trackCount):
            Album(
                id: album.id,
                title: album.title,
                artists: artists,
                thumbnailURL: album.thumbnailURL,
                year: album.year,
                trackCount: trackCount
            )
        }
    }

    private static func copy(
        _ song: Song,
        artists: [Artist],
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
        song.artists.contains { !$0.name.isEmpty && $0.name != "Unknown Artist" }
    }

    private static func hasResolvedTitle(_ song: Song) -> Bool {
        !song.title.isEmpty && song.title != "Loading..."
    }
}

extension QueueSongMetadata {
    static func resolvedArtists(existing: [Artist], fetched: [Artist]) -> [Artist] {
        guard !fetched.isEmpty else { return existing }
        if fetched.contains(where: \.hasNavigableId) {
            return fetched
        }
        let existingIsPlaceholder = !existing.isEmpty && existing.allSatisfy(\.isUnresolvedPlaceholder)
        return existing.isEmpty || existingIsPlaceholder ? fetched : existing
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
