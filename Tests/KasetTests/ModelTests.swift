import Foundation
import Testing
@testable import Kaset

@Suite(.tags(.model))
struct ModelTests {
    @Test("Two versions of a song share a video ID but are not equal")
    func songEquality() {
        let loading = Song.unresolved(videoId: "v")
        var loaded = loading
        #expect(loaded == loading)
        loaded.title = "Title"
        #expect(loaded != loading)
        #expect(HomeSectionItem.song(loaded) != .song(loading))
        loaded = loading
        loaded.videoCounterpartId = "video"
        #expect(HomeSectionItem.song(loaded) != .song(loading))
    }

    @Test("Track counts read as songs and are empty when unknown", arguments: [(Int?.some(1), "1 song"), (25, "25 songs"), (nil, "")])
    func playlistTrackCountDisplay(count: Int?, expected: String) {
        #expect(Playlist(id: "PL1", title: "Playlist", description: nil, thumbnailURL: nil, trackCount: count).trackCountDisplay == expected)
    }

    @Test("A collection detail exposes its playlist and falls back to the loaded track count")
    func playlistDetail() {
        let playlist = Playlist(
            id: "PL123",
            title: "Test Playlist",
            description: "A description",
            thumbnailURL: nil,
            trackCount: nil,
            author: .text("Test Author")
        )
        let songs = (1 ... 2).map { Song(id: "\($0)", title: "Song \($0)", artists: [], videoId: "v\($0)") }
        let detail = TrackCollectionDetail(playlist: playlist, tracks: songs, duration: "6:20")
        #expect(detail.collection.id == .playlist("PL123"))
        #expect(detail.collection.displayTitle == "Test Playlist")
        #expect(detail.collection.artists.map(\.name) == ["Test Author"])
        #expect(detail.duration == "6:20")
        #expect(detail.trackCountDisplay == "2 songs")
    }

    @Test("A collection is credited to all of its artists, or to those of its tracks when it names none")
    func collectionCredits() {
        let both = [Credit.artist(Artist(id: "UC1", name: "First")), .artist(Artist(id: "UC2", name: "Second"))]
        var album = TestFixtures.makeAlbum()
        album.artists = both
        let entries = TestFixtures.makeSongs(count: 2).map { PlaylistEntry($0) }
        #expect(TrackCollectionDetail(collection: .album(album), entries: entries).credits == both)
        album.artists = []
        #expect(TrackCollectionDetail(collection: .album(album), entries: entries).credits.map(\.name) == ["Artist 0", "Artist 1"])
    }

    @Test("Album artists join for display and are empty when unknown")
    func albumArtistsDisplay() {
        let artists = [Credit.text("Artist A"), .text("Artist B")]
        #expect(Album(id: "al", title: "Album", artists: artists, thumbnailURL: nil, year: nil, trackCount: nil).artistsDisplay == "Artist A, Artist B")
        #expect(Album(id: "al", title: "Album", artists: [], thumbnailURL: nil, year: nil, trackCount: nil).artistsDisplay.isEmpty)
    }

    @Test(
        "Only channel and library artist IDs become artist links",
        arguments: [
            ("UCxxxxxxxxxxxxxxxxxxxxxxx", true),
            ("MPLAUCxxxxxxxxxxxxxxxxxxxxxxx", true),
            ("a1b2c3d4e5f6a7b8c9d0e1f2a3b4c5d6", false),
            ("550e8400-e29b-41d4-a716-446655440000", false),
            ("", false),
        ]
    )
    func legacyArtistCredits(id: String, expected: Bool) throws {
        let credit = try JSONDecoder().decode(Credit.self, from: Data(#"{"id": "\#(id)", "name": "Artist"}"#.utf8))
        #expect(credit.name == "Artist")
        #expect((credit.artist?.id == "UCxxxxxxxxxxxxxxxxxxxxxxx") == expected)
        #expect((credit.destination != nil) == expected)
    }

    @Test("Legacy artist payloads without a profile kind decode as unknown")
    func decodeLegacyArtist() throws {
        let json = #"{"id": "UC123", "name": "Legacy Artist", "subtitle": "123 subscribers", "profileKind": "retired"}"#
        let artist = try JSONDecoder().decode(Artist.self, from: Data(json.utf8))
        #expect(artist.name == "Legacy Artist")
        #expect(artist.subtitle == "123 subscribers")
        #expect(artist.profileKind == .unknown)
    }

    @Test("Legacy song payloads default to playable, not explicit, and unresolved video")
    func decodeLegacySong() throws {
        let json = #"{"id": "song-1", "title": "Legacy Song", "artists": [{"id": "UC123", "name": "Legacy Artist"}], "videoId": "video-1"}"#
        let song = try JSONDecoder().decode(Song.self, from: Data(json.utf8))
        #expect(song.title == "Legacy Song")
        #expect(song.artists.first?.artist?.profileKind == .unknown)
        #expect(song.isPlayable)
        #expect(!song.isExplicit)
        #expect(song.videoAvailability == .unresolved)
    }

    @Test("Video availability keeps the hasVideo key and its nullable Bool encoding")
    func videoAvailabilityEncoding() throws {
        let base = #""id": "v", "title": "T", "artists": [], "videoId": "v""#
        let decode = { (hasVideo: String) throws -> VideoAvailability in
            try JSONDecoder().decode(Song.self, from: Data("{\(base), \"hasVideo\": \(hasVideo)}".utf8)).videoAvailability
        }
        #expect(try decode("true") == .available)
        #expect(try decode("false") == .unavailable)
        #expect(try decode("null") == .unresolved)
        for availability in [VideoAvailability.unresolved, .unavailable, .available] {
            let song = Song(id: "v", title: "T", artists: [], videoId: "v", videoAvailability: availability)
            let encoded = try JSON(data: JSONEncoder().encode(song))
            #expect(encoded["hasVideo"].bool == (availability == .unresolved ? nil : availability == .available))
            #expect(try JSONDecoder().decode(Song.self, from: JSONEncoder().encode(song)).videoAvailability == availability)
        }
    }

    @Test("Legacy album payloads without artists decode to an empty list")
    func decodeLegacyAlbum() throws {
        let album = try JSONDecoder().decode(Album.self, from: Data(#"{"id": "MPREb_1", "title": "Album"}"#.utf8))
        #expect(album.artists.isEmpty)
        #expect(album.artistsDisplay.isEmpty)
    }

    @Test("Song Codable round-trip preserves its metadata")
    func songRoundTrip() throws {
        let original = Song(id: "explicit-1", title: "Explicit Song", artists: [.artist(Artist(id: "UC1", name: "Artist"))], videoId: "explicit-1", isExplicit: true)
        let decoded = try JSONDecoder().decode(Song.self, from: JSONEncoder().encode(original))
        #expect(decoded.isExplicit == true)
        #expect(decoded.title == "Explicit Song")
        #expect(decoded.artists == original.artists)
    }

    @Test("Placeholder text saved by older versions decodes as unknown")
    func decodeLegacyPlaceholders() throws {
        let json = #"{"id": "v", "title": "Loading...", "artists": [{"id": "unknown", "name": "Unknown Artist"}], "videoId": "v"}"#
        let song = try JSONDecoder().decode(Song.self, from: Data(json.utf8))
        #expect(song.title == nil)
        #expect(song.artists.isEmpty)
        #expect(QueueSongMetadata.needsEnrichment(song))

        let real = #"{"id": "v", "title": "Loading...", "artists": [{"id": "UC1", "name": "Artist"}], "videoId": "v"}"#
        #expect(try JSONDecoder().decode(Song.self, from: Data(real.utf8)).title == "Loading...")
    }

    @Test("Legacy playlist payloads with a string author decode to an text credit")
    func decodeLegacyPlaylist() throws {
        let json = #"{"id": "PL123", "title": "Legacy Playlist", "description": "A saved playlist", "trackCount": 12, "author": "Legacy Curator"}"#
        let playlist = try JSONDecoder().decode(Playlist.self, from: Data(json.utf8))
        #expect(playlist.title == "Legacy Playlist")
        #expect(playlist.author == .text("Legacy Curator"))

        let flattened = #"{"id": "PL123", "title": "Legacy Playlist", "author": {"id": "inline", "name": "Legacy Curator • 145 songs"}}"#
        #expect(try JSONDecoder().decode(Playlist.self, from: Data(flattened.utf8)).author == .text("Legacy Curator"))
        #expect(!playlist.canDelete)
    }
}
