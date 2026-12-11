import Foundation
import Testing
@testable import Kaset

@Suite(.tags(.parser))
struct HomeResponseParserTests {
    private static func text(_ value: String) -> JSON {
        ["runs": [["text": .string(value)]]]
    }

    private static func carousel(_ title: String, _ items: [JSON]) -> JSON {
        ["musicCarouselShelfRenderer": [
            "header": ["musicCarouselShelfBasicHeaderRenderer": ["title": self.text(title)]],
            "contents": .array(items),
        ]]
    }

    private static func button(_ title: String, browseId: String, params: String? = nil) -> JSON {
        var endpoint: [String: JSON] = ["browseId": .string(browseId)]
        endpoint["params"] = params.map(JSON.string)
        return ["musicNavigationButtonRenderer": [
            "buttonText": Self.text(title),
            "clickCommand": ["browseEndpoint": .object(endpoint)],
            "solid": ["leftStripeColor": 4_294_901_760],
        ]]
    }

    @Test("Browse fixture parses shelves of songs and albums in order")
    func browseFixture() throws {
        let page = try HomeResponseParser.parse(TestFixtures.json("home_response"))

        #expect(page.items.map(\.title) == ["Quick picks", "Recommended albums"])
        #expect(page.next == nil)
        guard case let .song(song) = page.items[0].items.first, case let .album(album) = page.items[1].items.first else {
            Issue.record("Expected a song then an album")
            return
        }
        #expect(song.videoId == "dQw4w9WgXcQ")
        #expect(song.artists.map(\.name) == ["Rick Astley"])
        #expect(album.id == "MPREb_test123")
        #expect(album.title == "Test Album")
    }

    @Test("Initial and continuation pages expose the next continuation and skip empty shelves")
    func continuations() {
        let song: JSON = ["musicTwoRowItemRenderer": [
            "title": Self.text("Song"),
            "navigationEndpoint": ["watchEndpoint": ["videoId": "v1"]],
        ]]
        let list: JSON = [
            "contents": [Self.carousel("Top 100 Charts", []), Self.carousel("Mix", [song])],
            "continuations": [["nextContinuationData": ["continuation": "next-token"]]],
        ]
        let browse: JSON = ["contents": ["singleColumnBrowseResultsRenderer": ["tabs": [["tabRenderer": ["content": ["sectionListRenderer": list]]]]]]]
        let continuation: JSON = ["continuationContents": ["sectionListContinuation": list]]

        for page in [HomeResponseParser.parse(browse), HomeResponseParser.parse(continuation)] {
            #expect(page.items.map(\.title) == ["Mix"])
            #expect(page.next == "next-token")
        }
        #expect(HomeResponseParser.parse([:]).items.isEmpty)
    }

    @Test("Two-row watch items keep explicit badges, video type and subtitle artists")
    func twoRowSongs() {
        let item: JSON = ["musicTwoRowItemRenderer": [
            "title": Self.text("Video"),
            "subtitle": ["runs": [["text": "Artist Name"], ["text": " • "], ["text": "10M views"]]],
            "subtitleBadges": [["musicInlineBadgeRenderer": ["icon": ["iconType": "MUSIC_EXPLICIT_BADGE"]]]],
            "navigationEndpoint": ["watchEndpoint": [
                "videoId": "video123",
                "watchEndpointMusicSupportedConfigs": ["watchEndpointMusicConfig": ["musicVideoType": "MUSIC_VIDEO_TYPE_OMV"]],
            ]],
        ]]

        guard case let .song(song) = HomeResponseParser.item(item) else {
            Issue.record("Expected a song")
            return
        }
        #expect(song.videoId == "video123")
        #expect(song.isExplicit == true)
        #expect(song.musicVideoType == .omv)
        #expect(song.artists.map(\.name) == ["Artist Name"])
    }

    @Test("Navigation buttons become mood-category playlists with optional params")
    func navigationButtons() throws {
        let grid: JSON = ["gridRenderer": [
            "header": ["gridHeaderRenderer": ["title": Self.text("Moods")]],
            "items": [
                Self.button("Chill", browseId: "FEmusic_moods_and_genres_category", params: "chill-params"),
                Self.button("Focus", browseId: "FEmusic_moods_focus"),
            ],
        ]]

        let section = try #require(HomeResponseParser.section(grid))
        let playlists = section.items.compactMap { item -> Playlist? in
            guard case let .playlist(playlist) = item else { return nil }
            return playlist
        }

        #expect(section.title == "Moods")
        #expect(!section.isChart)
        #expect(playlists.map(\.id) == ["FEmusic_moods_and_genres_category_chill-params", "FEmusic_moods_focus"])
        #expect(playlists[0].moodCategoryEndpoint == MoodCategoryEndpoint(browseId: "FEmusic_moods_and_genres_category", params: "chill-params"))
        #expect(playlists[0].description == "#FF0000")
        #expect(playlists[1].moodCategoryEndpoint == nil)
    }

    @Test("Responsive browse rows map library artist pages to artists")
    func libraryArtistRow() {
        let row: JSON = ["musicResponsiveListItemRenderer": [
            "navigationEndpoint": ["browseEndpoint": [
                "browseId": "MPLAUC1234567890",
                "browseEndpointContextSupportedConfigs": ["browseEndpointContextMusicConfig": ["pageType": "MUSIC_PAGE_TYPE_LIBRARY_ARTIST"]],
            ]],
            "flexColumns": [["musicResponsiveListItemFlexColumnRenderer": ["text": Self.text("Library Artist")]]],
        ]]

        guard case let .artist(artist) = HomeResponseParser.item(row) else {
            Issue.record("Expected an artist")
            return
        }
        #expect(artist.id == "MPLAUC1234567890")
        #expect(artist.name == "Library Artist")
    }
}
