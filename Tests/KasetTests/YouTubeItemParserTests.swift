import Foundation
import Testing
@testable import Kaset

@Suite("YouTube item parsing", .tags(.parser))
struct YouTubeItemParserTests {
    private static func lockup(_ id: String, stats: [String]) -> JSON {
        let parts = { (texts: [String]) -> JSON in ["metadataParts": .array(texts.map { ["text": ["content": .string($0)]] })] }
        return [
            "contentType": "LOCKUP_CONTENT_TYPE_VIDEO", "contentId": .string(id),
            "metadata": ["lockupMetadataViewModel": [
                "title": ["content": "Video"],
                "metadata": ["contentMetadataViewModel": ["metadataRows": [parts(["Channel"]), parts(stats)]]],
            ]],
        ]
    }

    @Test("Shorts IDs that start with a dash or contain one survive", arguments: ["-abc123", "ab-c123", "abc123"])
    func shortsID(id: String) {
        let video = YouTubeItemParser.short([
            "entityId": .string("shorts-shelf-item-\(id)"), "overlayMetadata": ["primaryText": ["content": "Short"]],
        ])
        #expect(video?.videoId == id)
    }

    @Test("A publish date is not repeated as the view count", arguments: [
        (["2 days ago"], nil), (["1K views", "2 days ago"], "1K views"), (["12 watching"], "12 watching"),
    ] as [([String], String?)])
    func lockupStats(stats: [String], views: String?) throws {
        let video = try #require(YouTubeItemParser.video(["lockupViewModel": Self.lockup("a", stats: stats)]))
        #expect(video.viewCountText == views)
        #expect(video.publishedText == (stats.contains("2 days ago") ? "2 days ago" : nil))
    }

    @Test("Search results repeated within the first page appear once")
    func searchDeduplicates() {
        let item: JSON = ["lockupViewModel": Self.lockup("a", stats: [])]
        let response = YouTubeFeedParser.search(["contents": ["twoColumnSearchResultsRenderer": ["primaryContents": [
            "sectionListRenderer": ["contents": [
                ["itemSectionRenderer": ["contents": [item, item]]],
                ["continuationItemRenderer": ["continuationEndpoint": ["continuationCommand": ["token": "next"]]]],
            ]],
        ]]]])
        #expect(response.videos.map(\.videoId) == ["a"])
        #expect(response.next == "next")
    }

    @Test("Feeds ignore renderers that hold only panels")
    func panelsAreIgnored() {
        #expect(YouTubeFeedParser.collect(["engagementPanels": [["lockupViewModel": Self.lockup("a", stats: [])]]]).videos.isEmpty)
    }
}
