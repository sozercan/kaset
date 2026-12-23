import Foundation
import Testing
@testable import Kaset

@Suite(.tags(.model))
struct ShareableTests {
    @Test("Songs and playlists share watch and playlist URLs")
    func songAndPlaylistURLs() {
        let song = Song(id: "test-song", title: "Song", artists: [], videoId: "dQw4w9WgXcQ")
        let playlist = Playlist(id: "PLtest123", title: "Playlist", description: nil, thumbnailURL: nil, trackCount: 5, author: nil)
        #expect(song.shareURL?.absoluteString == "https://music.youtube.com/watch?v=dQw4w9WgXcQ")
        #expect(playlist.shareURL?.absoluteString == "https://music.youtube.com/playlist?list=PLtest123")
        #expect(TestFixtures.makePlaylist(id: "VLPLtest123").shareURL == playlist.shareURL)
    }

    @Test("Albums share their page or audio playlist URL, and unrecognized IDs share nothing", arguments: [
        ("MPREb_test123", "https://music.youtube.com/browse/MPREb_test123"),
        ("OLAK5uy_test456", "https://music.youtube.com/playlist?list=OLAK5uy_test456"),
        ("550e8400-e29b-41d4-a716-446655440000", nil),
    ])
    func albumURL(id: AlbumID, expected: String?) {
        let album = Album(id: id, title: "Album", artists: [], thumbnailURL: nil, year: nil, trackCount: nil)
        #expect(album.shareURL?.absoluteString == expected)
    }

    @Test("Artists share their public channel URL, including library artists", arguments: [
        ("UCuAXFkgsw1L7xaCfnd5JJOw", "https://music.youtube.com/channel/UCuAXFkgsw1L7xaCfnd5JJOw"),
        ("MPLAUC1234567890", "https://music.youtube.com/channel/UC1234567890"),
        ("550e8400-e29b-41d4-a716-446655440000", nil),
        ("some-other-id", nil),
    ])
    func artistURL(id: String, expected: String?) {
        #expect(Artist(id: ChannelID(id), name: "Artist", thumbnailURL: nil).shareURL?.absoluteString == expected)
    }
}
