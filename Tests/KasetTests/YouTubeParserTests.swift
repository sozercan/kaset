import Foundation
import Testing
@testable import Kaset

@Suite("YouTube parsers", .tags(.parser))
struct YouTubeParserTests {
    private static func fixture(_ name: String) throws -> JSON {
        let url = try #require(Bundle.module.url(forResource: name, withExtension: "json"))
        return try JSON(data: Data(contentsOf: url))
    }

    @Test("Search fixtures parse videos, channels, and playlists")
    func search() throws {
        let video = try #require(YouTubeFeedParser.search(Self.fixture("youtube_search")).videos.first)
        #expect(video.videoId == "u2rYp8AMuSg")
        #expect(video.title == "WWDC25: Embracing Swift concurrency | Apple")
        #expect(video.channelName == "Apple Developer")
        #expect(video.channelId == "UCwrVwiJllwhJUKXKmjLcckQ")
        #expect(video.duration == 1681)
        #expect(video.thumbnailURL != nil)

        let channel = try #require(YouTubeFeedParser.search(Self.fixture("youtube_search_channels")).channels.first)
        #expect(channel.channelId == "UCHnyfMqiRRG1u-2MsSQLbXA")
        #expect(channel.name == "Veritasium")
        #expect(channel.handle == "@veritasium")
        #expect(channel.subscriberCountText == "20.8M subscribers")

        let playlist = try #require(YouTubeFeedParser.search(Self.fixture("youtube_search_playlists")).playlists.first)
        #expect(playlist.source == .playlist(.list(id: "PLXIclLvfETS0GFbNbRpwCgh1CGwO6hLrv")))
    }

    @Test("Feed fixtures collect grid and card videos; a signed-out home has none")
    func feeds() throws {
        #expect(try YouTubeFeedParser.homeBundle(Self.fixture("youtube_home")).feed.items.isEmpty)

        let gaming = try YouTubeFeedParser.collect(Self.fixture("youtube_destination_gaming"))
        #expect(gaming.page.items.count == 12)
        #expect(gaming.shorts.isEmpty)
        let grid = try #require(gaming.videos.first { $0.videoId == "XaIPf-LpCI0" })
        #expect(grid.channelName == "ESL Counter-Strike")
        #expect(grid.channelId == "UCPq2ETz4aAGo2Z-8JisDPIA")
        #expect(grid.viewCountText == "2.7M views")
        #expect(gaming.videos.first { $0.videoId == "ibY5qR4CYU8" }?.duration == 86)
    }

    @Test("Home bundles parse untapped chips with tokens and non-empty shelves")
    func homeBundle() {
        let chip = { (title: String, token: String?, selected: Bool) -> JSON in
            let endpoint: JSON = token.map { ["continuationCommand": ["token": .string($0)]] } ?? .null
            return ["chipCloudChipRenderer": [
                "text": ["simpleText": .string(title)], "isSelected": .bool(selected), "navigationEndpoint": endpoint,
            ]]
        }
        let shelf = { (title: String, ids: [String]) -> JSON in
            ["richSectionRenderer": ["content": ["richShelfRenderer": [
                "title": ["runs": [["text": .string(title)]]],
                "contents": .array(ids.map { ["richItemRenderer": ["content": ["videoRenderer": [
                    "videoId": .string($0), "title": ["runs": [["text": .string("Video \($0)")]]],
                ]]]] }),
            ]]]]
        }
        let bundle = YouTubeFeedParser.homeBundle(["contents": ["twoColumnBrowseResultsRenderer": ["tabs": [
            ["tabRenderer": ["content": ["richGridRenderer": [
                "header": ["feedFilterChipBarRenderer": ["contents": [
                    chip("All", nil, true), chip("Gaming", "tok-gaming", false), chip("Broken", nil, false),
                ]]],
                "contents": [shelf("Breaking news", ["n1", "n2"]), shelf("Empty", [])],
            ]]]],
        ]]]])

        #expect(bundle.chips.map(\.continuation) == ["tok-gaming"])
        #expect(bundle.shelves.map(\.title) == ["Breaking news"])
        #expect(bundle.shelves.first?.kind == .shelf)
        #expect(bundle.shelves.first?.videos.map(\.videoId) == ["n1", "n2"])
    }

    @Test("Watch next fixture parses metadata, related videos, description, and comments")
    func watchNext() throws {
        let data = try WatchNextParser.parse(Self.fixture("youtube_watch_next"), videoId: "dQw4w9WgXcQ")
        #expect(data.videoTitle == "Rick Astley - Never Gonna Give You Up (Official Video) (4K Remaster)")
        #expect(data.viewCountText == "1,781,910,755 views")
        #expect(data.publishedText == "16 years ago")
        #expect(data.channel?.name == "Rick Astley")
        let related = try #require(data.related.first)
        #expect(related.videoId == "pAMZjmDGFRQ")
        #expect(related.channelName == "Plingoro")
        #expect(related.duration == 1030)
        #expect(data.descriptionText?.hasPrefix("The official video for") == true)
        #expect(data.commentsContinuation != nil)
        #expect(data.rating == .neutral)
    }

    @Test("Descriptions prefer the structured panel, then runs, then secondary info")
    func descriptions() {
        let structured: JSON = ["engagementPanelSectionListRenderer": ["content": ["structuredDescriptionContentRenderer": ["items": [
            ["expandableVideoDescriptionBodyRenderer": ["attributedDescriptionBodyText": ["content": "Structured"]]],
        ]]]]]
        let secondary: JSON = ["twoColumnWatchNextResults": ["results": ["results": ["contents": [
            ["videoSecondaryInfoRenderer": ["attributedDescription": ["content": "Secondary"]]],
        ]]]]]
        let runs: JSON = ["descriptionBodyText": ["runs": [["text": "00:00 A\n"], ["text": "03:00 B"]]]]

        #expect(WatchNextParser.parse(["engagementPanels": [structured], "contents": secondary], videoId: "a").descriptionText == "Structured")
        #expect(WatchNextParser.parse(["contents": secondary], videoId: "a").descriptionText == "Secondary")
        #expect(WatchNextParser.parse(["engagementPanels": [runs]], videoId: "a").descriptionText == "00:00 A\n03:00 B")
    }

    @Test("Chapters come from the player bar with macro-marker end bounds, else deduplicated markers")
    func chapters() {
        let canonical = WatchNextParser.chapters([
            "playerOverlays": ["playerOverlayRenderer": ["decoratedPlayerBarRenderer": ["decoratedPlayerBarRenderer": ["playerBar": [
                "multiMarkersPlayerBarRenderer": ["markersMap": [["key": "DESCRIPTION_CHAPTERS", "value": ["chapters": [
                    Self.chapter("Introduction", 0, "intro"), Self.chapter("Single-threaded code", 197, "single"),
                ]]]]],
            ]]]]],
            "engagementPanels": [Self.markers([
                Self.marker("Introduction", 0, 197, "video-1"), Self.marker("Single-threaded code", 197, 360, "video-1"),
            ])],
        ], videoId: "video-1")
        let fallback = WatchNextParser.chapters([
            "engagementPanels": [Self.markers([
                Self.marker("Introduction", 0, 197, "video-1"), Self.marker("Introduction", 0, 197, "video-1"),
                Self.marker("Other", 45, 90, "other-video"), Self.marker("Single-threaded code", 197, 360, "video-1"),
            ])],
        ], videoId: "video-1")

        for chapters in [canonical, fallback] {
            #expect(chapters.map(\.title) == ["Introduction", "Single-threaded code"])
            #expect(chapters.map(\.startTime) == [0, 197])
            #expect(chapters.map(\.endTime) == [197, 360])
            #expect(chapters.first?.thumbnailURL?.absoluteString == "https://example.com/intro-336.jpg")
        }
        #expect(canonical.allSatisfy { $0.videoId == "video-1" })
        #expect(canonical.first?.timeText == nil)
        #expect(fallback.first?.timeText == "0:00")
        #expect(WatchNextParser.chapters(["frameworkUpdates": ["entityBatchUpdate": ["mutations": [["payload": ["macroMarkersListEntity": [
            "markersList": ["markerType": "MARKER_TYPE_HEATMAP", "markers": [["startMillis": "0", "durationMillis": "1000"]]],
        ]]]]]]], videoId: "video-1").isEmpty)
    }

    private static func thumbnail(_ name: String) -> JSON {
        ["thumbnails": [
            ["url": .string("https://example.com/\(name)-168.jpg"), "width": 168],
            ["url": .string("https://example.com/\(name)-336.jpg"), "width": 336],
        ]]
    }

    private static func chapter(_ title: String, _ start: Int, _ name: String) -> JSON {
        ["chapterRenderer": [
            "timeRangeStartMillis": .number(Double(start * 1000)), "title": ["simpleText": .string(title)], "thumbnail": self.thumbnail(name),
        ]]
    }

    private static func markers(_ items: [JSON]) -> JSON {
        ["engagementPanelSectionListRenderer": ["content": ["macroMarkersListRenderer": ["contents": .array(items)]]]]
    }

    private static func marker(_ title: String, _ start: Int, _ end: Int, _ video: String) -> JSON {
        ["macroMarkersListItemRenderer": [
            "title": ["runs": [["text": .string(title)]]],
            "timeDescription": ["simpleText": .string(String(format: "%d:%02d", start / 60, start % 60))],
            "thumbnail": self.thumbnail(title == "Introduction" ? "intro" : "single"),
            "onTap": ["watchEndpoint": ["videoId": .string(video), "startTimeSeconds": .number(Double(start))]],
            "repeatButton": ["toggleButtonRenderer": ["defaultServiceEndpoint": ["repeatChapterCommand": [
                "startTimeMs": .string("\(start * 1000)"), "endTimeMs": .string("\(end * 1000)"),
            ]]]],
        ]]
    }

    @Test("Channel and playlist fixtures parse metadata and videos")
    func channelAndPlaylist() throws {
        let channel = try #require(try YouTubeFeedParser.channel(Self.fixture("youtube_channel"), channelId: "UC_x5XG1OV2P6uZZ5FSM9Ttw"))
        #expect(channel.channel.name == "Google for Developers")
        #expect(channel.channel.thumbnailURL != nil)
        #expect(channel.channel.descriptionSnippet?.isEmpty == false)
        #expect(channel.channel.subscriberCountText == "2.65M subscribers")
        #expect(!channel.videos.isEmpty)

        let playlist = try YouTubeFeedParser.playlist(Self.fixture("youtube_playlist"), reference: .list(id: "PLsyeobzWxl7poL9JTVyndKe62ieoN-MZ3"))
        #expect(playlist.playlist.title == "Python for Beginners (Full Course) | Programming Tutorial")
        #expect(playlist.playlist.videoCountText == "125 videos")
        let first = try #require(playlist.videos.first)
        #expect(first.channelName == nil)
        #expect(first.viewCountText == "9.4M views")
        #expect(first.publishedText == "7 years ago")
        #expect(first.duration == 66)
    }

    @Test("Comments parse entity payloads, toolbar actions, and replies")
    func comments() throws {
        let entity = YouTubeCommentsParser.parse([
            "frameworkUpdates": ["entityBatchUpdate": ["mutations": [
                ["entityKey": "key-c1", "payload": ["commentEntityPayload": [
                    "properties": ["commentId": "c1", "content": ["content": "Nice video"], "publishedTime": "2 days ago"],
                    "author": ["displayName": "@someone", "channelId": "UCauthor", "isCurrentUser": true],
                    "toolbar": ["likeCountNotliked": "42"],
                ]]],
                ["entityKey": "key-s1", "payload": ["engagementToolbarSurfaceEntityPayload": [
                    "likeCommand": ["innertubeCommand": ["performCommentActionEndpoint": ["action": "like-token"]]],
                    "dislikeCommand": ["innertubeCommand": ["performCommentActionEndpoint": ["action": "dislike-token"]]],
                ]]],
            ]]],
            "onResponseReceivedEndpoints": [["appendContinuationItemsAction": ["continuationItems": [
                ["commentThreadRenderer": [
                    "commentViewModel": ["commentViewModel": ["commentId": "c1", "commentKey": "key-c1", "toolbarSurfaceKey": "key-s1"]],
                    "replies": ["commentRepliesRenderer": ["contents": [
                        ["continuationItemRenderer": ["continuationEndpoint": ["continuationCommand": ["token": "replies-token"]]]],
                    ]]],
                ]],
                ["continuationItemRenderer": ["continuationEndpoint": ["continuationCommand": ["token": "next-page"]]]],
            ]]]],
        ])
        let comment = try #require(entity.comments.first)
        #expect([comment.id, comment.author, comment.text] == ["c1", "@someone", "Nice video"])
        #expect(comment.publishedText == "2 days ago")
        #expect(comment.likeCountText == "42")
        #expect(comment.authorChannelId == "UCauthor")
        #expect(comment.isMine)
        #expect(comment.actions.like == "like-token")
        #expect(comment.actions.dislike == "dislike-token")
        #expect(comment.repliesContinuation == "replies-token")
        #expect(entity.next == "next-page")
    }

    @Test("Comments parse legacy renderers and create params")
    func legacyComments() {
        let legacy = YouTubeCommentsParser.parse([
            "onResponseReceivedEndpoints": [["appendContinuationItemsAction": ["continuationItems": [
                ["commentThreadRenderer": ["comment": ["commentRenderer": [
                    "commentId": "legacy1", "contentText": ["runs": [["text": "Old style"]]], "authorText": ["simpleText": "@old"],
                ]]]],
            ]]]],
            "header": ["commentsHeaderRenderer": ["createRenderer": ["commentSimpleboxRenderer": ["submitButton": ["buttonRenderer": [
                "serviceEndpoint": ["createCommentEndpoint": ["createCommentParams": "create-params-token"]],
            ]]]]]],
        ])
        #expect(legacy.comments.map(\.text) == ["Old style"])
        #expect(legacy.createCommentParams == "create-params-token")
    }

    @Test("Unique keeps the first occurrence in order")
    func unique() {
        let videos = ["a", "b", "a"].map { MockYouTubeClient.makeVideo(videoId: $0) }
        #expect(YouTubeFeedParser.unique(videos).map(\.videoId) == ["a", "b"])
    }
}
