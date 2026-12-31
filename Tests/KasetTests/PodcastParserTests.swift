import Foundation
import Testing
@testable import Kaset

@Suite(.tags(.parser))
struct PodcastParserTests {
    private static func text(_ value: String) -> JSON {
        ["runs": [["text": .string(value)]]]
    }

    private static func show(_ id: String) -> JSON {
        ["musicTwoRowItemRenderer": [
            "title": self.text("Show \(id)"),
            "subtitle": self.text("Host"),
            "navigationEndpoint": ["browseEndpoint": ["browseId": .string(id)]],
        ]]
    }

    private static func episode(_ videoId: String, extra: [String: JSON] = [:]) -> JSON {
        var renderer: [String: JSON] = [
            "title": Self.text("Episode \(videoId)"),
            "subtitle": ["runs": [["text": "Show", "navigationEndpoint": ["browseEndpoint": ["browseId": "MPSPPLshow"]]]]],
            "onTap": ["watchEndpoint": ["videoId": .string(videoId)]],
            "durationText": Self.text("42 min"),
            "publishedTimeText": Self.text("Jul 18, 2026"),
        ]
        renderer.merge(extra) { $1 }
        return ["musicMultiRowListItemRenderer": .object(renderer)]
    }

    private static func shelf(_ items: [JSON], next: String?) -> JSON {
        var shelf: [String: JSON] = ["contents": .array(items)]
        shelf["continuations"] = next.map { [["nextContinuationData": ["continuation": .string($0)]]] }
        return .object(shelf)
    }

    @Test("Discovery pages parse carousels and shelves, and continuations expose the next token")
    func discovery() {
        let carousel: JSON = ["musicCarouselShelfRenderer": [
            "header": ["musicCarouselShelfBasicHeaderRenderer": ["title": Self.text("Popular shows")]],
            "contents": [Self.show("MPSPPLa"), Self.show("MPSPPLb")],
        ]]
        let episodes: JSON = ["musicShelfRenderer": ["title": Self.text("Episodes"), "contents": [Self.episode("e1")]]]
        let list: JSON = ["contents": [carousel, episodes, ["musicShelfRenderer": [:]]], "continuations": [["nextContinuationData": ["continuation": "more"]]]]
        let browse: JSON = ["contents": ["singleColumnBrowseResultsRenderer": ["tabs": [["tabRenderer": ["content": ["sectionListRenderer": list]]]]]]]

        let page = PodcastParser.parseDiscovery(browse)
        #expect(page.items.map(\.title) == ["Popular shows", "Episodes"])
        #expect(page.items[0].items.map(\.id) == ["MPSPPLa", "MPSPPLb"])
        #expect(page.next == "more")

        let continuation = PodcastParser.parseDiscovery(["continuationContents": ["sectionListContinuation": ["contents": [carousel]]]])
        #expect(continuation.items.map(\.title) == ["Popular shows"])
        #expect(continuation.next == nil)
        #expect(PodcastParser.parseDiscovery([:]).items.isEmpty)
    }

    @Test("Show detail merges headers, episodes, subscription state and continuation")
    func showDetail() {
        let detailHeader: JSON = ["musicDetailHeaderRenderer": [
            "title": Self.text("Fallback Title"),
            "thumbnail": ["musicThumbnailRenderer": ["thumbnail": ["thumbnails": [["url": "https://example.com/show.jpg"]]]]],
        ]]
        let responsive: JSON = ["musicResponsiveHeaderRenderer": [
            "title": Self.text("Show Title"),
            "subtitle": Self.text("Show Author"),
            "description": Self.text("About the show"),
            "buttons": [["toggleButtonRenderer": ["isToggled": true]]],
        ]]
        let data: JSON = ["header": detailHeader, "contents": ["twoColumnBrowseResultsRenderer": [
            "tabs": [["tabRenderer": ["content": ["sectionListRenderer": ["contents": [responsive]]]]]],
            "secondaryContents": ["sectionListRenderer": ["contents": [["musicShelfRenderer": Self.shelf([Self.episode("e1"), Self.episode("e2")], next: "episodes-next")]]]],
        ]]]

        let detail = PodcastParser.parseShowDetail(data, showId: "MPSPPLshow")

        #expect(detail.show.title == "Show Title")
        #expect(detail.show.author == "Show Author")
        #expect(detail.show.description == "About the show")
        #expect(detail.show.thumbnailURL?.absoluteString == "https://example.com/show.jpg")
        #expect(detail.show.episodeCount == 2)
        #expect(detail.episodes.map(\.id) == ["e1", "e2"])
        #expect(detail.episodes.first?.showBrowseId == "MPSPPLshow")
        #expect(detail.episodes.first?.durationSeconds == 2520)
        #expect(detail.isSubscribed)
        #expect(detail.continuationToken == "episodes-next")
        #expect(PodcastParser.parseShowDetail([:], showId: "MPSPPLx").show.title.isEmpty)
    }

    @Test("Episode continuations parse episodes and the next token")
    func episodesContinuation() {
        let data: JSON = ["continuationContents": ["musicShelfContinuation": Self.shelf([Self.episode("e3")], next: nil)]]
        let continuation = PodcastParser.parseEpisodesContinuation(data)
        #expect(continuation.episodes.map(\.id) == ["e3"])
        #expect(continuation.continuationToken == nil)
        #expect(PodcastParser.parseEpisodesContinuation([:]).episodes.isEmpty)
    }

    @Test("Played state comes from structured progress signals rather than English text")
    func playedSignals() throws {
        func parsed(_ extra: [String: JSON]) throws -> PodcastEpisode {
            let data: JSON = ["continuationContents": ["musicShelfContinuation": ["contents": [Self.episode("e", extra: extra)]]]]
            return try #require(PodcastParser.parseEpisodesContinuation(data).episodes.first)
        }

        let partial = try parsed(["playbackProgress": ["musicPlaybackProgressRenderer": ["playbackProgressPercentage": 40]]])
        #expect(partial.playbackProgress == 0.4)
        #expect(!partial.isPlayed)
        #expect(try parsed(["playbackProgress": ["playbackProgressPercentage": 97]]).isPlayed)
        #expect(try parsed(["playbackState": "PLAYBACK_STATE_PLAYED"]).isPlayed)
        #expect(try parsed(["playedText": Self.text("Oynatıldı")]).isPlayed)
        let template = Self.text("Played")
        let unplayed: [[String: JSON]] = [
            ["playbackProgress": ["musicPlaybackProgressRenderer": ["playbackProgressPercentage": 0, "playedText": template]]],
            ["playbackProgress": ["musicPlaybackProgressRenderer": ["playbackProgressPercentage": 0]], "playedText": template],
            ["isPlayed": false, "playedText": template],
            ["isPlayed": false, "playbackState": "PLAYED"],
        ]
        for extra in unplayed {
            #expect(try !parsed(extra).isPlayed)
        }
    }
}
