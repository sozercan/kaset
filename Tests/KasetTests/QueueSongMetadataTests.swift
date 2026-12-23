import Foundation
import Testing
@testable import Kaset

@Suite(.tags(.model))
struct QueueSongMetadataTests {
    @Test("Queue songs use fallback artist album and thumbnail while preserving playback metadata")
    func queueSongsUseFallbacksAndPreserveMetadata() {
        let fallbackAlbum = Album(
            id: "MPRE-fallback",
            title: "Fallback Album",
            artists: [.text("Album Artist")],
            thumbnailURL: URL(string: "https://example.com/album.jpg"),
            year: "2024",
            trackCount: 2
        )
        let song = Song(
            id: "song-1",
            title: "Song 1",
            artists: [],
            duration: 120,
            videoId: "video-1",
            isPlayable: false,
            videoAvailability: .available,
            musicVideoType: .omv,
            likeStatus: .like,
            libraryMembership: .saved,
            isExplicit: true,
            playlistSetVideoId: "playlist-occurrence-1",
            audioTrackVideoId: "audio-1"
        )

        let preparedSong = QueueSongMetadata.songsForQueue(
            [song],
            fallbackAlbum: fallbackAlbum
        ).first

        #expect(preparedSong?.artists.map(\.name) == ["Album Artist"])
        #expect(preparedSong?.album == fallbackAlbum)
        #expect(preparedSong?.thumbnailURL == fallbackAlbum.thumbnailURL)
        #expect(preparedSong?.isPlayable == false)
        #expect(preparedSong?.videoAvailability == .available)
        #expect(preparedSong?.musicVideoType == .omv)
        #expect(preparedSong?.likeStatus == .like)
        #expect(preparedSong?.libraryMembership == .saved)
        #expect(preparedSong?.isExplicit == true)
        #expect(preparedSong?.playlistSetVideoId == "playlist-occurrence-1")
        #expect(preparedSong?.audioTrackVideoId == "audio-1")
    }

    @Test("A playlist never becomes the album or artist of its tracks")
    func playlistIsNotTrackMetadata() {
        let playlist = TestFixtures.makePlaylist(id: "VLPL-mix", title: "Road Trip")
        let tracks = [
            Song(id: "bare", title: "Bare", artists: [], videoId: "bare"),
            Song(id: "blocked", title: "Blocked", artists: [], videoId: "blocked", isPlayable: false),
        ]

        let songs = QueueSongMetadata.playableSongs(tracks, in: .playlist(playlist))

        #expect(songs.map(\.videoId) == ["bare"])
        #expect(songs.first?.album == nil)
        #expect(songs.first?.artists.isEmpty == true)
        #expect(songs.first?.thumbnailURL == playlist.thumbnailURL)
    }

    @Test("An album supplies the album and artist its tracks leave out")
    func albumFillsTrackMetadata() {
        let album = TestFixtures.makeAlbum()
        let track = Song(id: "bare", title: "Bare", artists: [], videoId: "bare")

        let song = QueueSongMetadata.playableSongs([track], in: .album(album)).first

        #expect(song?.album == album)
        #expect(song?.artists.map(\.name) == album.artists.map(\.name))
    }

    @Test("Metadata merges keep the playlist occurrence identifier")
    func mergesKeepPlaylistOccurrence() {
        var track = Song(id: "v1", title: nil, artists: [], videoId: "v1")
        track.playlistSetVideoId = "playlist-occurrence-1"
        let fetched = Song(id: "v1", title: "Title", artists: [.artist(Artist(id: "UC1", name: "Artist"))], videoId: "v1")

        let merged = QueueSongMetadata.merging(current: track, response: fetched, includesAccountMetadata: true)
        let mergedFetched = QueueSongMetadata.mergingFetched(fetched, into: track, likeStatus: nil, includesLibrary: true)

        #expect(merged.playlistSetVideoId == "playlist-occurrence-1")
        #expect(mergedFetched.playlistSetVideoId == "playlist-occurrence-1")
        #expect([merged.title, mergedFetched.title] == ["Title", "Title"])
    }

    @Test("Refreshed metadata decides the explicit badge")
    func refreshedMetadataDecidesExplicitBadge() {
        let track = Song(id: "v1", title: "Title", artists: [], videoId: "v1", isExplicit: true)
        let clean = Song(id: "v1", title: "Title", artists: [], videoId: "v1")
        let explicit = Song(id: "v1", title: "Title", artists: [], videoId: "v1", isExplicit: true)

        #expect(!QueueSongMetadata.mergingFetched(clean, into: track, likeStatus: nil, includesLibrary: true).isExplicit)
        #expect(QueueSongMetadata.mergingFetched(explicit, into: clean, likeStatus: nil, includesLibrary: true).isExplicit)
    }

    @Test("Album playback songs preserve album year and use loaded track count")
    func albumPlaybackSongsPreserveAlbumYearAndLoadedTrackCount() {
        let album = TestFixtures.makeAlbum(id: "MPRE-album", title: "Album Title", artistName: "Album Artist", year: "1999")
        let track = Song(
            id: "track-1",
            title: "Track 1",
            artists: [],
            thumbnailURL: nil,
            videoId: "track-1"
        )

        let preparedTrack = QueueSongMetadata.albumSongs(
            [track],
            album: album,
            purpose: .playback(trackCount: 1)
        ).first

        #expect(preparedTrack?.artists.map(\.name) == ["Album Artist"])
        #expect(preparedTrack?.album?.id == "MPRE-album")
        #expect(preparedTrack?.album?.title == "Album Title")
        #expect(preparedTrack?.album?.artists.map(\.name) == ["Album Artist"])
        #expect(preparedTrack?.album?.year == "1999")
        #expect(preparedTrack?.album?.trackCount == 1)
        #expect(preparedTrack?.thumbnailURL == album.thumbnailURL)
    }
}
