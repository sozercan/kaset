import Foundation
import Testing
@testable import Kaset

@Suite("YouTube facts in other languages", .tags(.parser))
struct YouTubeLocalizedFactsTests {
    private static func lockup(rows: [[JSON]], badge: String, style: String = "THUMBNAIL_OVERLAY_BADGE_STYLE_DEFAULT") -> JSON {
        ["lockupViewModel": [
            "contentType": "LOCKUP_CONTENT_TYPE_VIDEO", "contentId": "video",
            "contentImage": ["thumbnailViewModel": ["overlays": [["thumbnailBottomOverlayViewModel": ["badges": [
                ["thumbnailBadgeViewModel": ["text": .string(badge), "badgeStyle": .string(style)]],
            ]]]]]],
            "metadata": ["lockupMetadataViewModel": [
                "title": ["content": "Titel"],
                "metadata": ["contentMetadataViewModel": ["metadataRows": .array(rows.map { ["metadataParts": .array($0)] })]],
            ]],
        ]]
    }

    private static func part(_ text: String) -> JSON {
        ["text": ["content": .string(text)]]
    }

    private static func video(_ json: JSON) throws -> YouTubeVideo {
        try #require(YouTubeFeedParser.collect(json).videos.first)
    }

    @Test("Views and date come from their position, not from English words", arguments: [
        ("594 Mio.", "vor 17 Jahren"), ("9352回視聴", "1 日前"), ("210M", "17y ago"),
    ])
    func statistics(views: String, published: String) throws {
        let video = try Self.video(Self.lockup(rows: [[Self.part("Kanal")], [Self.part(views), Self.part(published)], []], badge: "3:54"))
        #expect(video.channelName == "Kanal")
        #expect(video.viewCountText == views)
        #expect(video.publishedText == published)
    }

    @Test("A playlist page's single row holds views and date, not a channel")
    func playlistRow() throws {
        let video = try Self.video(Self.lockup(rows: [[Self.part("10 Mio. Aufrufe"), Self.part("vor 8 Jahren")]], badge: "1:06"))
        #expect(video.channelName == nil)
        #expect(video.viewCountText == "10 Mio. Aufrufe")
        #expect(video.publishedText == "vor 8 Jahren")
    }

    @Test("Durations written with periods are still durations", arguments: [("9.26", 566), ("2.31.47", 9107), ("3:24", 204)])
    func durations(text: String, seconds: Int) throws {
        #expect(try Self.video(Self.lockup(rows: [], badge: text)).duration == TimeInterval(seconds))
    }

    @Test("A live badge is recognised by its style in any language")
    func live() throws {
        let video = try Self.video(Self.lockup(
            rows: [[Self.part("Lofi Girl")], [Self.part("13 ألف مشاهد حاليًا")]], badge: "بث مباشر", style: "THUMBNAIL_OVERLAY_BADGE_STYLE_LIVE"
        ))
        #expect(video.isLive)
        #expect(video.duration == nil)
        #expect(video.viewCountText == "13 ألف مشاهد حاليًا")
        #expect(video.publishedText == nil)
        #expect(try !Self.video(Self.lockup(rows: [], badge: "LIVE")).isLive)
    }

    @Test("Channel and playlist counts are read from their fields")
    func counts() throws {
        let channel = try #require(YouTubeFeedParser.channel([
            "metadata": ["channelMetadataRenderer": ["title": "Kanal", "externalId": "UC1"]],
            "header": ["pageHeaderRenderer": ["content": ["pageHeaderViewModel": ["metadata": ["contentMetadataViewModel": ["metadataRows": [
                ["metadataParts": [Self.part("@kanal")]],
                ["metadataParts": [
                    ["text": ["content": "2,69 Mio. Abonnenten"], "accessibilityLabel": "2,69 Millionen Abonnenten"], Self.part("6145 Videos"),
                ]],
            ]]]]]]],
        ], channelId: "UC1"))
        #expect(channel.channel.subscriberCountText == "2,69 Mio. Abonnenten")

        let topic = try #require(YouTubeFeedParser.channel([
            "metadata": ["channelMetadataRenderer": ["title": "音楽", "externalId": "UC2"]],
            "header": ["carouselHeaderRenderer": ["contents": [["topicChannelDetailsRenderer": [
                "subscribeButton": ["subscribeButtonRenderer": ["subscriberCountText": ["simpleText": "チャンネル登録者数 1.28億人"]]],
            ]]]]],
        ], channelId: "UC2"))
        #expect(topic.channel.subscriberCountText == "チャンネル登録者数 1.28億人")

        let playlist = YouTubeFeedParser.playlist(
            ["header": ["playlistHeaderRenderer": ["numVideosText": ["runs": [["text": "124"], ["text": " 本の動画"]]]]]], reference: .list(id: "PL1")
        )
        #expect(playlist.playlist.videoCountText == "124 本の動画")

        let modern = YouTubeFeedParser.playlist([
            "header": ["pageHeaderRenderer": ["pageTitle": "再生リスト"]],
            "sidebar": ["playlistSidebarRenderer": ["items": [["playlistSidebarPrimaryInfoRenderer": ["stats": [
                ["runs": [["text": "182"], ["text": " 本の動画"]]], ["simpleText": "1,045,685,495回視聴"],
            ]]]]]],
        ], reference: .list(id: "PL1"))
        #expect(modern.playlist.videoCountText == "182 本の動画")
    }
}
