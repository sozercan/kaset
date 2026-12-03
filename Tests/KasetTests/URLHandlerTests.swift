import Foundation
import Testing
@testable import Kaset

struct URLHandlerTests {
    @Test("Parse watch URL extracts video ID")
    func parseWatchURL() throws {
        let url = try #require(URL(string: "https://music.youtube.com/watch?v=dQw4w9WgXcQ"))
        let result = URLHandler.parse(url)

        guard case let .song(videoId) = result else {
            Issue.record("Expected song result")
            return
        }
        #expect(videoId == "dQw4w9WgXcQ")
    }

    @Test("Parse playlist URL extracts playlist ID")
    func parsePlaylistURL() throws {
        let url = try #require(URL(string: "https://music.youtube.com/playlist?list=PLtest123"))
        let result = URLHandler.parse(url)

        guard case let .playlist(id) = result else {
            Issue.record("Expected playlist result")
            return
        }
        #expect(id == "PLtest123")
    }

    @Test("Parse album browse URL extracts album ID")
    func parseAlbumBrowseURL() throws {
        let url = try #require(URL(string: "https://music.youtube.com/browse/MPREb_test123"))
        let result = URLHandler.parse(url)

        guard case let .album(id) = result else {
            Issue.record("Expected album result")
            return
        }
        #expect(id == "MPREb_test123")
    }

    @Test("Parse OLAK album browse URL extracts album ID")
    func parseOLAKAlbumBrowseURL() throws {
        let url = try #require(URL(string: "https://music.youtube.com/browse/OLAK5uy_test456"))
        let result = URLHandler.parse(url)

        guard case let .album(id) = result else {
            Issue.record("Expected album result")
            return
        }
        #expect(id == "OLAK5uy_test456")
    }

    @Test("Parse playlist browse URL (VLPL format) extracts playlist ID")
    func parsePlaylistBrowseURL() throws {
        let url = try #require(URL(string: "https://music.youtube.com/browse/VLPLtest789"))
        let result = URLHandler.parse(url)

        guard case let .playlist(id) = result else {
            Issue.record("Expected playlist result")
            return
        }
        #expect(id == "PLtest789")
    }

    @Test("Parse channel URL extracts artist ID")
    func parseChannelURL() throws {
        let url = try #require(URL(string: "https://music.youtube.com/channel/UCuAXFkgsw1L7xaCfnd5JJOw"))
        let result = URLHandler.parse(url)

        guard case let .artist(id) = result else {
            Issue.record("Expected artist result")
            return
        }
        #expect(id == "UCuAXFkgsw1L7xaCfnd5JJOw")
    }

    @Test("Parse browse URL with UC prefix extracts as artist")
    func parseBrowseArtistURL() throws {
        let url = try #require(URL(string: "https://music.youtube.com/browse/UCtest123"))
        let result = URLHandler.parse(url)

        guard case let .artist(id) = result else {
            Issue.record("Expected artist result")
            return
        }
        #expect(id == "UCtest123")
    }

    @Test("Parse browse URL with MPLAUC prefix extracts as artist")
    func parseBrowseLibraryArtistURL() throws {
        let url = try #require(URL(string: "https://music.youtube.com/browse/MPLAUCtest123"))
        let result = URLHandler.parse(url)

        guard case let .artist(id) = result else {
            Issue.record("Expected artist result")
            return
        }
        #expect(id == "MPLAUCtest123")
    }

    @Test("Parse kaset://play URL extracts video ID")
    func parseKasetPlayURL() throws {
        let url = try #require(URL(string: "kaset://play?v=abc123"))
        let result = URLHandler.parse(url)

        guard case let .song(videoId) = result else {
            Issue.record("Expected song result")
            return
        }
        #expect(videoId == "abc123")
    }

    @Test("Parse kaset://playlist URL extracts playlist ID")
    func parseKasetPlaylistURL() throws {
        let url = try #require(URL(string: "kaset://playlist?list=PLmylist"))
        let result = URLHandler.parse(url)

        guard case let .playlist(id) = result else {
            Issue.record("Expected playlist result")
            return
        }
        #expect(id == "PLmylist")
    }

    @Test("Parse kaset://album URL extracts album ID")
    func parseKasetAlbumURL() throws {
        let url = try #require(URL(string: "kaset://album?id=MPREb_album"))
        let result = URLHandler.parse(url)

        guard case let .album(id) = result else {
            Issue.record("Expected album result")
            return
        }
        #expect(id == "MPREb_album")
    }

    @Test("Parse kaset://artist URL extracts artist ID")
    func parseKasetArtistURL() throws {
        let url = try #require(URL(string: "kaset://artist?id=UCchannel"))
        let result = URLHandler.parse(url)

        guard case let .artist(id) = result else {
            Issue.record("Expected artist result")
            return
        }
        #expect(id == "UCchannel")
    }

    @Test(
        "kaset://open routes a wrapped web link",
        arguments: [
            ("https://www.youtube.com/watch?v=dQw4w9WgXcQ&list=PLtest&t=42", URLHandler.ParsedContent.youtubeVideo(videoId: "dQw4w9WgXcQ")),
            ("https://youtu.be/dQw4w9WgXcQ?si=share", .youtubeVideo(videoId: "dQw4w9WgXcQ")),
            ("https://music.youtube.com/watch?v=dQw4w9WgXcQ&list=RDAMVM", .song(videoId: "dQw4w9WgXcQ")),
            ("https://music.youtube.com/playlist?list=PLtest123", .playlist(id: "PLtest123")),
        ]
    )
    func parseKasetOpenURL(webURL: String, expected: URLHandler.ParsedContent) throws {
        var components = URLComponents()
        components.scheme = "kaset"
        components.host = "open"
        components.queryItems = [URLQueryItem(name: "url", value: webURL)]
        let url = try #require(components.url)

        #expect(URLHandler.parse(url) == expected)
    }

    @Test("kaset://open accepts the browser extension's encodeURIComponent output")
    func parseKasetOpenURLFromBrowserExtension() throws {
        let url = try #require(URL(string: "kaset://open?url=https%3A%2F%2Fwww.youtube.com%2Fwatch%3Fv%3DdQw4w9WgXcQ%26list%3DPL1%26t%3D4s"))
        #expect(URLHandler.parse(url) == .youtubeVideo(videoId: "dQw4w9WgXcQ"))
    }

    @Test(
        "kaset://open rejects missing, non-web, and unsupported targets",
        arguments: [
            "kaset://open",
            "kaset://open?url=",
            "kaset://open?url=kaset%3A%2F%2Fplay%3Fv%3DdQw4w9WgXcQ",
            "kaset://open?url=file%3A%2F%2F%2Fetc%2Fhosts",
            "kaset://open?url=https%3A%2F%2Fexample.com%2Fwatch%3Fv%3DdQw4w9WgXcQ",
            "kaset://open?url=https%3A%2F%2Fwww.youtube.com%2Ffeed%2Fsubscriptions",
        ]
    )
    func parseKasetOpenURLRejectsInvalidTargets(rawURL: String) throws {
        let url = try #require(URL(string: rawURL))
        #expect(URLHandler.parse(url) == nil)
    }

    @Test("Unrecognized URL returns nil")
    func parseUnrecognizedURL() throws {
        let url = try #require(URL(string: "https://example.com/test"))
        let result = URLHandler.parse(url)

        #expect(result == nil)
    }

    @Test("YouTube Music URL without parameters returns nil")
    func parseYTMusicWithoutParams() throws {
        let url = try #require(URL(string: "https://music.youtube.com/watch"))
        let result = URLHandler.parse(url)

        #expect(result == nil)
    }

    @Test("Empty video ID returns nil")
    func parseEmptyVideoID() throws {
        let url = try #require(URL(string: "https://music.youtube.com/watch?v="))
        let result = URLHandler.parse(url)

        #expect(result == nil)
    }

    @Test("Regular YouTube watch URL parses as a YouTube video")
    func parseRegularYouTubeURL() throws {
        let url = try #require(URL(string: "https://www.youtube.com/watch?v=dQw4w9WgXcQ"))
        let result = URLHandler.parse(url)

        #expect(result == .youtubeVideo(videoId: "dQw4w9WgXcQ"))
    }

    @Test("youtu.be short URL parses as a YouTube video")
    func parseYoutuBeURL() throws {
        let url = try #require(URL(string: "https://youtu.be/dQw4w9WgXcQ"))
        let result = URLHandler.parse(url)

        #expect(result == .youtubeVideo(videoId: "dQw4w9WgXcQ"))
    }

    @Test("YouTube non-watch pages are not recognized")
    func parseYouTubeNonWatchURL() throws {
        let url = try #require(URL(string: "https://www.youtube.com/feed/subscriptions"))
        let result = URLHandler.parse(url)

        #expect(result == nil)
    }

    @Test("YouTube watch URL without a video ID returns nil")
    func parseYouTubeWatchWithoutId() throws {
        let url = try #require(URL(string: "https://www.youtube.com/watch"))
        let result = URLHandler.parse(url)

        #expect(result == nil)
    }

    @Test(
        "Only playback links reveal the main window",
        arguments: [
            (URLHandler.ParsedContent.song(videoId: "mock-video"), true),
            (.youtubeVideo(videoId: "mock-video"), true),
            (.album(id: "MPREb_mock"), false),
            (.artist(id: "UCmock"), false),
            (.playlist(id: "OLAK5uy_mock"), false),
        ]
    )
    func revealsMainWindow(content: URLHandler.ParsedContent, reveals: Bool) {
        #expect(content.revealsMainWindow == reveals)
    }
}
