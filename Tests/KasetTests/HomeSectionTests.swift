import Foundation
import Testing
@testable import Kaset

@Suite(.tags(.model))
struct HomeSectionTests {
    @Test("Song item ID has correct prefix")
    func songItemId() {
        let song = Song(
            id: "video123",
            title: "Test Song",
            artists: [],
            album: nil,
            duration: nil,
            thumbnailURL: nil,
            videoId: "video123"
        )

        let item = HomeSectionItem.song(song)
        #expect(item.id == "song-video123")
    }

    @Test("Album item ID has correct prefix")
    func albumItemId() {
        let album = Album(
            id: "album456",
            title: "Test Album",
            artists: [],
            thumbnailURL: nil,
            year: nil,
            trackCount: nil
        )

        let item = HomeSectionItem.album(album)
        #expect(item.id == "album-album456")
    }

    @Test("Playlist item ID has correct prefix")
    func playlistItemId() {
        let playlist = Playlist(
            id: "playlist789",
            title: "Test Playlist",
            description: nil,
            thumbnailURL: nil,
            trackCount: nil,
            author: nil
        )

        let item = HomeSectionItem.playlist(playlist)
        #expect(item.id == "playlist-playlist789")
    }

    @Test("Artist item ID has correct prefix")
    func artistItemId() {
        let artist = Artist(id: "artist111", name: "Test Artist")

        let item = HomeSectionItem.artist(artist)
        #expect(item.id == "artist-artist111")
    }

    @Test("Song item returns song title")
    func songItemTitle() {
        let song = Song(
            id: "1",
            title: "Amazing Song",
            artists: [],
            album: nil,
            duration: nil,
            thumbnailURL: nil,
            videoId: "1"
        )

        let item = HomeSectionItem.song(song)
        #expect(item.title == "Amazing Song")
    }

    @Test("Album item returns album title")
    func albumItemTitle() {
        let album = Album(
            id: "1",
            title: "Great Album",
            artists: [],
            thumbnailURL: nil,
            year: nil,
            trackCount: nil
        )

        let item = HomeSectionItem.album(album)
        #expect(item.title == "Great Album")
    }

    @Test("Playlist item returns playlist title")
    func playlistItemTitle() {
        let playlist = Playlist(
            id: "1",
            title: "My Playlist",
            description: nil,
            thumbnailURL: nil,
            trackCount: nil,
            author: nil
        )

        let item = HomeSectionItem.playlist(playlist)
        #expect(item.title == "My Playlist")
    }

    @Test("Artist item returns artist name")
    func artistItemTitle() {
        let artist = Artist(id: "1", name: "Famous Artist")

        let item = HomeSectionItem.artist(artist)
        #expect(item.title == "Famous Artist")
    }

    @Test("Song item subtitle shows artists")
    func songItemSubtitle() {
        let artists = [Artist(id: "a1", name: "Artist One"), Artist(id: "a2", name: "Artist Two")]
        let song = Song(
            id: "1",
            title: "Song",
            artists: artists,
            album: nil,
            duration: nil,
            thumbnailURL: nil,
            videoId: "1"
        )

        let item = HomeSectionItem.song(song)
        #expect(item.subtitle == "Artist One, Artist Two")
    }

    @Test("Album item subtitle shows artists")
    func albumItemSubtitle() {
        let artists = [Artist(id: "a1", name: "Album Artist")]
        let album = Album(
            id: "1",
            title: "Album",
            artists: artists,
            thumbnailURL: nil,
            year: nil,
            trackCount: nil
        )

        let item = HomeSectionItem.album(album)
        #expect(item.subtitle == "Album Artist")
    }

    @Test("Playlist item subtitle shows author")
    func playlistItemSubtitle() {
        let playlist = Playlist(
            id: "1",
            title: "Playlist",
            description: nil,
            thumbnailURL: nil,
            trackCount: nil,
            author: Artist.inline(name: "Playlist Author", namespace: "playlist-author")
        )

        let item = HomeSectionItem.playlist(playlist)
        #expect(item.subtitle == "Playlist Author")
    }

    @Test("Artist item subtitle is 'Artist'")
    func artistItemSubtitle() {
        let artist = Artist(id: "1", name: "Artist")

        let item = HomeSectionItem.artist(artist)
        #expect(item.subtitle == "Artist")
    }

    @Test("Home card subtitle moves media type after name")
    func homeCardSubtitleMovesMediaTypeAfterName() {
        let song = Song(
            id: "1",
            title: "Song",
            artists: [
                Artist.inline(name: "Song", namespace: "content-type"),
                Artist.inline(name: "Hurricane", namespace: "artist"),
            ],
            videoId: "1"
        )

        let item = HomeSectionItem.song(song)
        #expect(item.homeCardSubtitle == "Hurricane - Song")
    }

    @Test("Home card subtitle separates name from view count")
    func homeCardSubtitleSeparatesNameFromViewCount() {
        let song = Song(
            id: "1",
            title: "Video",
            artists: [
                Artist.inline(name: "videos", namespace: "channel"),
                Artist.inline(name: "5M views", namespace: "metadata"),
            ],
            videoId: "1"
        )

        let item = HomeSectionItem.song(song)
        #expect(item.homeCardSubtitle == "videos - 5M views")
    }

    @Test("Home card playlist subtitle uses hyphen separator")
    func homeCardPlaylistSubtitleUsesHyphenSeparator() {
        let playlist = Playlist(
            id: "PL1",
            title: "Playlist",
            description: nil,
            thumbnailURL: nil,
            trackCount: nil,
            author: Artist.inline(name: "Wejdi • 1,783 tracks", namespace: "playlist-author")
        )

        let item = HomeSectionItem.playlist(playlist)
        #expect(item.homeCardSubtitle == "Wejdi - 1,783 tracks")
    }

    @Test("Home card subtitle keeps artist-only subtitle unchanged")
    func homeCardSubtitleKeepsArtistOnlySubtitleUnchanged() {
        let song = Song(
            id: "1",
            title: "Song",
            artists: [Artist(id: "a1", name: "Artist One"), Artist(id: "a2", name: "Artist Two")],
            videoId: "1"
        )

        let item = HomeSectionItem.song(song)
        #expect(item.homeCardSubtitle == "Artist One, Artist Two")
    }
}
