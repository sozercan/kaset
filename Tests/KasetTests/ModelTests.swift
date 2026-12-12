import Foundation
import Testing
@testable import Kaset

@Suite(.tags(.model))
struct ModelTests {
    @Test("Songs and artists compare by identity")
    func identityEquality() {
        let first = Song(id: "a", title: "One", artists: [], videoId: "v")
        let second = Song(id: "b", title: "Two", artists: [], videoId: "v")
        #expect(first == second)
        #expect(Set([first, second]).count == 1)
        #expect(Set([Artist(id: "A1", name: "Artist"), Artist(id: "A1", name: "Artist")]).count == 1)
    }

    @Test("Album and playlist IDs are detected from their prefixes", arguments: [("OLAK5uy_abc", true), ("MPREb_xyz123", true), ("PLtest123", false)])
    func playlistIsAlbum(id: String, expected: Bool) {
        let playlist = Playlist(id: id, title: "Title", description: nil, thumbnailURL: nil, trackCount: 10)
        #expect(playlist.isAlbum == expected)
        #expect(PlaylistDetail(playlist: playlist, tracks: []).isAlbum == expected)
    }

    @Test("Track counts read as songs and are empty when unknown", arguments: [(Int?.some(1), "1 song"), (25, "25 songs"), (nil, "")])
    func playlistTrackCountDisplay(count: Int?, expected: String) {
        #expect(Playlist(id: "PL1", title: "Playlist", description: nil, thumbnailURL: nil, trackCount: count).trackCountDisplay == expected)
    }

    @Test("PlaylistDetail exposes its playlist and falls back to the loaded track count")
    func playlistDetail() {
        let playlist = Playlist(
            id: "PL123",
            title: "Test Playlist",
            description: "A description",
            thumbnailURL: nil,
            trackCount: nil,
            author: Artist.inline(name: "Test Author", namespace: "playlist-author")
        )
        let songs = (1 ... 2).map { Song(id: "\($0)", title: "Song \($0)", artists: [], videoId: "v\($0)") }
        let detail = PlaylistDetail(playlist: playlist, tracks: songs, duration: "6:20", libraryTargetId: "VLPL123")
        #expect(detail.id == "PL123")
        #expect(detail.title == "Test Playlist")
        #expect(detail.description == "A description")
        #expect(detail.author?.name == "Test Author")
        #expect(detail.duration == "6:20")
        #expect(detail.libraryTargetId == "VLPL123")
        #expect(detail.resolvedTrackCount == 2)
        #expect(detail.trackCountDisplay == "2 songs")
    }

    @Test("Album artists join for display and are empty when unknown")
    func albumArtistsDisplay() {
        let artists = [Artist(id: "a1", name: "Artist A"), Artist(id: "a2", name: "Artist B")]
        #expect(Album(id: "al", title: "Album", artists: artists, thumbnailURL: nil, year: nil, trackCount: nil).artistsDisplay == "Artist A, Artist B")
        #expect(Album(id: "al", title: "Album", artists: [], thumbnailURL: nil, year: nil, trackCount: nil).artistsDisplay.isEmpty)
    }

    @Test(
        "Only channel and library artist IDs are navigable",
        arguments: [
            ("UCxxxxxxxxxxxxxxxxxxxxxxx", true),
            ("MPLAUCxxxxxxxxxxxxxxxxxxxxxxx", true),
            ("a1b2c3d4e5f6a7b8c9d0e1f2a3b4c5d6", false),
            ("550e8400-e29b-41d4-a716-446655440000", false),
            ("", false),
        ]
    )
    func artistNavigableId(id: String, expected: Bool) {
        #expect(Artist(id: id, name: "Artist").hasNavigableId == expected)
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
        #expect(song.artists.first?.profileKind == .unknown)
        #expect(song.isPlayable)
        #expect(!song.isExplicit)
        #expect(song.libraryMembership == .unknown)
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

    @Test("Library membership keeps the isInLibrary key and its nullable Bool encoding")
    func libraryMembershipEncoding() throws {
        for membership in [LibraryMembership.unknown, .notSaved, .saved] {
            let song = Song(id: "v", title: "T", artists: [], videoId: "v", libraryMembership: membership)
            let encoded = try JSON(data: JSONEncoder().encode(song))
            #expect(encoded["isInLibrary"].bool == (membership == .unknown ? nil : membership == .saved))
            #expect(try JSONDecoder().decode(Song.self, from: JSONEncoder().encode(song)).libraryMembership == membership)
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
        let original = Song(id: "explicit-1", title: "Explicit Song", artists: [Artist(id: "UC1", name: "Artist")], videoId: "explicit-1", isExplicit: true)
        let decoded = try JSONDecoder().decode(Song.self, from: JSONEncoder().encode(original))
        #expect(decoded.isExplicit == true)
        #expect(decoded.title == "Explicit Song")
        #expect(decoded.artists == original.artists)
    }

    @Test("Legacy playlist payloads with a string author decode to an inline artist")
    func decodeLegacyPlaylist() throws {
        let json = #"{"id": "PL123", "title": "Legacy Playlist", "description": "A saved playlist", "trackCount": 12, "author": "Legacy Curator"}"#
        let playlist = try JSONDecoder().decode(Playlist.self, from: Data(json.utf8))
        #expect(playlist.title == "Legacy Playlist")
        #expect(playlist.author == Artist.inline(name: "Legacy Curator", namespace: "playlist-author"))
        #expect(playlist.author?.profileKind == .unknown)
        #expect(!playlist.canDelete)
    }
}
