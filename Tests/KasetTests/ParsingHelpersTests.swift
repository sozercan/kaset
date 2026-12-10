import Foundation
import Testing
@testable import Kaset

@Suite(.tags(.parser))
struct ParsingHelpersTests {
    private static func row(_ columns: [[JSON]], extra: [String: JSON] = [:]) -> JSON {
        var renderer = extra
        renderer["flexColumns"] = .array(columns.map { runs in
            ["musicResponsiveListItemFlexColumnRenderer": ["text": ["runs": .array(runs)]]]
        })
        return .object(renderer)
    }

    private static func link(_ text: String, _ browseId: String) -> JSON {
        ["text": .string(text), "navigationEndpoint": ["browseEndpoint": ["browseId": .string(browseId)]]]
    }

    @Test("Durations, counts, years and URLs parse from display text")
    func textHelpers() {
        #expect(ParsingHelpers.parseDuration("3:45") == 225)
        #expect(ParsingHelpers.parseDuration("1:02:03") == 3723)
        #expect(ParsingHelpers.parseDuration("invalid") == nil)
        #expect(ParsingHelpers.parseDuration("4") == nil)
        #expect(ParsingHelpers.accessibilityDuration("Play Song, 3 minutes, 21 seconds") == 201)
        #expect(ParsingHelpers.extractSongCount(from: "Playlist • 1,234 songs") == 1234)
        #expect(ParsingHelpers.extractSongCount(from: "No songs") == nil)
        #expect(ParsingHelpers.isYear("2024"))
        #expect(!ParsingHelpers.isYear("12345"))
        #expect(ParsingHelpers.normalizeURL("//example.com/a.jpg") == "https://example.com/a.jpg")
        #expect(ParsingHelpers.normalizeURL("https://example.com/a.jpg") == "https://example.com/a.jpg")
        #expect(ParsingHelpers.isChartSection("Top 100 Songs"))
        #expect(!ParsingHelpers.isChartSection("Quick picks"))
        #expect(ParsingHelpers.stableId(title: "a", components: "b") == ParsingHelpers.stableId(title: "a", components: "b"))
        #expect(ParsingHelpers.stableId(title: "a", components: "b") != ParsingHelpers.stableId(title: "a", components: "c"))
    }

    @Test("Responsive rows parse title, linked artists, album, duration, explicit badge and play state")
    func responsiveSong() throws {
        let row = Self.row(
            [
                [["text": "Billie Jean"]],
                [Self.link("Michael Jackson", "UC123"), ["text": " • "], Self.link("Thriller", "MPRE456"), ["text": " • "], ["text": "4:55"]],
            ],
            extra: [
                "playlistItemData": ["videoId": "v1", "playlistSetVideoId": "set-direct"],
                "badges": [["musicInlineBadgeRenderer": ["icon": ["iconType": "MUSIC_EXPLICIT_BADGE"]]]],
                "musicItemRendererDisplayPolicy": "MUSIC_ITEM_RENDERER_DISPLAY_POLICY_GREY_OUT",
            ]
        )

        let song = try #require(MusicItemParser.song(responsive: row))

        #expect(song.title == "Billie Jean")
        #expect(song.artists.map(\.id) == ["UC123"])
        #expect(song.album?.id == "MPRE456")
        #expect(song.duration == 295)
        #expect(song.isExplicit == true)
        #expect(song.isPlayable == false)
        #expect(song.playlistSetVideoId == "set-direct")
        #expect(MusicItemParser.song(responsive: Self.row([[["text": "No video"]]])) == nil)
    }

    @Test("Flex durations skip linked duration-looking runs and fall back to the accessibility label")
    func flexDurations() {
        #expect(MusicItemParser.flexDuration(Self.row([[["text": "T"]], [Self.link("4:44", "MPRE444")]])) == nil)
        #expect(MusicItemParser.flexDuration(Self.row([[["text": "T"]], [Self.link("4:44", "MPRE444"), ["text": "3:21"]]])) == 201)
        let label: JSON = ["musicItemThumbnailOverlayRenderer": ["content": ["musicPlayButtonRenderer": [
            "accessibilityPlayData": ["accessibilityData": ["label": "Play, 2 minutes, 5 seconds"]],
        ]]]]
        #expect(MusicItemParser.flexDuration(Self.row([[["text": "T"]]], extra: ["overlay": label])) == 125)
    }

    @Test("Flex artists accept library and numeric linked names and fall back to plain uploaded names")
    func flexArtists() {
        let linked = Self.row([[["text": "T"]], [Self.link("311", "UC311ArtistChannel"), ["text": " • "], ["text": "2026"]]])
        #expect(MusicItemParser.flexArtists(linked).map(\.name) == ["311"])

        let library = Self.row([[["text": "T"]], [Self.link("Library Artist", "MPLAUClibrary")]])
        #expect(MusicItemParser.flexArtists(library).map(\.id) == ["MPLAUClibrary"])

        let uploaded = Self.row([[["text": "T"]], [["text": "Upload Artist"], ["text": " • "], ["text": "Upload Album"]]])
        let artists = MusicItemParser.flexArtists(uploaded)
        #expect(artists.map(\.name) == ["Upload Artist"])
        #expect(artists.allSatisfy { !$0.hasNavigableId })

        let video = Self.row([[["text": "T"]], [["text": "Video"], ["text": " · "], ["text": "Fixture Creator"]]])
        #expect(MusicItemParser.flexArtists(video).map(\.name) == ["Fixture Creator"])
    }

    @Test("Playlist occurrence IDs fall back to remove-video menu actions but never use removedVideoId")
    func playlistSetVideoId() {
        let menu: JSON = ["menuServiceItemRenderer": ["serviceEndpoint": ["playlistEditEndpoint": ["actions": [
            ["action": "ACTION_REMOVE_VIDEO", "removedVideoId": "video-placeholder", "setVideoId": "set-from-menu"],
        ]]]]]
        let onlyRemoved: JSON = ["playlistEditEndpoint": ["actions": [["action": "ACTION_REMOVE_VIDEO", "removedVideoId": "video-placeholder"]]]]

        #expect((["menu": menu] as JSON).playlistSetVideoId == "set-from-menu")
        #expect((["menu": onlyRemoved] as JSON).playlistSetVideoId == nil)
    }
}
