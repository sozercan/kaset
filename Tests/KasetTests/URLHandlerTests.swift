import Foundation
import Testing
@testable import Kaset

struct URLHandlerTests {
    @Test("Recognized links parse to the content they name", arguments: [
        ("https://music.youtube.com/watch?v=dQw4w9WgXcQ", URLHandler.ParsedContent.song(videoId: "dQw4w9WgXcQ")),
        ("https://music.youtube.com/playlist?list=PLtest123", .playlist(id: "PLtest123")),
        ("https://music.youtube.com/browse/MPREb_test123", .album(id: "MPREb_test123")),
        ("https://music.youtube.com/browse/OLAK5uy_test456", .album(id: "OLAK5uy_test456")),
        ("https://music.youtube.com/browse/VLPLtest789", .playlist(id: "PLtest789")),
        ("https://music.youtube.com/channel/UCuAXFkgsw1L7xaCfnd5JJOw", .artist(id: "UCuAXFkgsw1L7xaCfnd5JJOw")),
        ("https://music.youtube.com/browse/UCtest123", .artist(id: "UCtest123")),
        ("https://music.youtube.com/browse/MPLAUCtest123", .artist(id: "MPLAUCtest123")),
        ("kaset://play?v=abc123", .song(videoId: "abc123")),
        ("KASET://play?v=abc123", .song(videoId: "abc123")),
        ("kaset://playlist?list=PLmylist", .playlist(id: "PLmylist")),
        ("kaset://album?id=MPREb_album", .album(id: "MPREb_album")),
        ("kaset://artist?id=UCchannel", .artist(id: "UCchannel")),
        ("https://www.youtube.com/watch?v=dQw4w9WgXcQ", .youtubeVideo(videoId: "dQw4w9WgXcQ")),
        ("https://youtu.be/dQw4w9WgXcQ", .youtubeVideo(videoId: "dQw4w9WgXcQ")),
        ("kaset://open?url=https%3A%2F%2Fwww.youtube.com%2Fwatch%3Fv%3DdQw4w9WgXcQ%26list%3DPL1%26t%3D4s", .youtubeVideo(videoId: "dQw4w9WgXcQ", startAt: 4)),
    ])
    func parses(rawURL: String, expected: URLHandler.ParsedContent) throws {
        #expect(try URLHandler.parse(#require(URL(string: rawURL))) == expected)
    }

    @Test("YouTube links carry an optional playback offset", arguments: [
        ("t=0", 0.0), ("t=1h2m3s", 3723), ("t=90s", 90), ("start=15", 15),
        ("t=", nil), ("t=-2", nil), ("t=2m3", nil), ("t=999999999999999999999", nil),
    ])
    func timestamp(query: String, expected: Double?) throws {
        let url = try #require(URL(string: "https://youtu.be/abc?\(query)"))
        #expect(URLHandler.parse(url) == .youtubeVideo(videoId: "abc", startAt: expected))
    }

    @Test("kaset://open routes a wrapped web link", arguments: [
        ("https://www.youtube.com/watch?v=dQw4w9WgXcQ&list=PLtest&t=42", URLHandler.ParsedContent.youtubeVideo(videoId: "dQw4w9WgXcQ", startAt: 42)),
        ("https://youtu.be/dQw4w9WgXcQ?si=share", .youtubeVideo(videoId: "dQw4w9WgXcQ")),
        ("https://music.youtube.com/watch?v=dQw4w9WgXcQ&list=RDAMVM", .song(videoId: "dQw4w9WgXcQ")),
        ("https://music.youtube.com/playlist?list=PLtest123", .playlist(id: "PLtest123")),
    ])
    func parsesWrappedLink(webURL: String, expected: URLHandler.ParsedContent) throws {
        var components = URLComponents()
        components.scheme = "kaset"
        components.host = "open"
        components.queryItems = [URLQueryItem(name: "url", value: webURL)]
        #expect(try URLHandler.parse(#require(components.url)) == expected)
    }

    @Test("Unsupported, empty, and non-web links are rejected", arguments: [
        "https://example.com/test",
        "https://music.youtube.com/watch",
        "https://music.youtube.com/watch?v=",
        "https://www.youtube.com/feed/subscriptions",
        "https://www.youtube.com/watch",
        "kaset://open",
        "kaset://open?url=",
        "kaset://open?url=kaset%3A%2F%2Fplay%3Fv%3DdQw4w9WgXcQ",
        "kaset://open?url=file%3A%2F%2F%2Fetc%2Fhosts",
        "kaset://open?url=https%3A%2F%2Fexample.com%2Fwatch%3Fv%3DdQw4w9WgXcQ",
        "kaset://open?url=https%3A%2F%2Fwww.youtube.com%2Ffeed%2Fsubscriptions",
    ])
    func rejects(rawURL: String) throws {
        #expect(try URLHandler.parse(#require(URL(string: rawURL))) == nil)
    }

    @Test("Playback and supported page links reveal the main window", arguments: [
        (URLHandler.ParsedContent.song(videoId: "mock-video"), true),
        (.youtubeVideo(videoId: "mock-video"), true),
        (.album(id: "MPREb_mock"), true),
        (.artist(id: "UCmock"), true),
        (.playlist(id: "OLAK5uy_mock"), true),
        (.playlist(id: "PL_mock"), false),
        (.artist(id: "not-an-artist"), false),
    ])
    func revealsMainWindow(content: URLHandler.ParsedContent, reveals: Bool) {
        #expect(content.revealsMainWindow == reveals)
    }
}
