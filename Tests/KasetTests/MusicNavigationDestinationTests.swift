import Foundation
import Testing
@testable import Kaset

@Suite("MusicNavigationDestination", .tags(.model))
struct MusicNavigationDestinationTests {
    @Test("Artist URLs open the artist page", arguments: [
        "kaset://artist?id=UCtest123",
        "kaset://artist?id=MPLAUCtest123",
        "https://music.youtube.com/channel/UCtest123",
        "https://music.youtube.com/browse/MPLAUCtest123",
        "kaset://open?url=https%3A%2F%2Fmusic.youtube.com%2Fchannel%2FUCtest123",
    ])
    func artistURLs(urlString: String) throws {
        let url = try #require(URL(string: urlString))
        let content = try #require(URLHandler.parse(url))

        guard case let .artist(artist) = MusicNavigationDestination(content) else {
            Issue.record("Expected an artist destination")
            return
        }
        #expect(artist.hasNavigableId)
        #expect(artist.name.isEmpty)
    }

    @Test("Album URLs open the album page", arguments: [
        ("kaset://album?id=MPREb_test123", "MPREb_test123"),
        ("kaset://album?id=OLAK5uy_test123", "OLAK5uy_test123"),
        ("https://music.youtube.com/browse/MPREb_test123", "MPREb_test123"),
        ("kaset://open?url=https%3A%2F%2Fmusic.youtube.com%2Fbrowse%2FMPREb_test123", "MPREb_test123"),
        ("https://music.youtube.com/playlist?list=OLAK5uy_test123", "OLAK5uy_test123"),
        ("kaset://playlist?list=OLAK5uy_test123", "OLAK5uy_test123"),
    ])
    func albumURLs(urlString: String, expectedID: String) throws {
        let url = try #require(URL(string: urlString))
        let content = try #require(URLHandler.parse(url))

        guard case let .album(album) = MusicNavigationDestination(content) else {
            Issue.record("Expected an album destination")
            return
        }
        #expect(album.id == expectedID)
        #expect(album.isAlbum)
    }

    @Test("IDs that are not albums or artists are rejected", arguments: [
        URLHandler.ParsedContent.artist(id: "not-a-channel"),
        .album(id: "FEmusic_home"),
        .album(id: "PLtest123"),
    ])
    func rejectsUnsupportedIDs(content: URLHandler.ParsedContent) {
        #expect(MusicNavigationDestination(content) == nil)
    }

    @Test("Songs, non-album playlists, and videos are not page destinations", arguments: [
        URLHandler.ParsedContent.song(videoId: "dQw4w9WgXcQ"),
        .playlist(id: "PLtest123"),
        .playlist(id: "RDCLAK5uy_test123"),
        .playlist(id: "MPREb_test123"),
        .youtubeVideo(videoId: "dQw4w9WgXcQ"),
    ])
    func ignoresNonPageContent(content: URLHandler.ParsedContent) {
        #expect(MusicNavigationDestination(content) == nil)
    }

    @Test("A request is consumed once, and a superseded request cannot be consumed")
    @MainActor
    func requestsAreConsumedOnce() throws {
        let requests = MusicNavigationRequests()
        let artist = Artist(id: "UCtest123", name: "")
        requests.request(.artist(artist))
        let first = try #require(requests.pending)
        requests.request(.artist(artist))
        let second = try #require(requests.pending)

        #expect(!requests.consume(first))
        #expect(requests.consume(second))
        #expect(requests.pending == nil)
        #expect(!requests.consume(second))
    }
}
