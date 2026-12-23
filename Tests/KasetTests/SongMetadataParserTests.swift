import Foundation
import Testing
@testable import Kaset

@Suite(.tags(.parser))
struct SongMetadataParserTests {
    private static func link(_ text: String, _ id: String) -> JSON {
        ["text": .string(text), "navigationEndpoint": ["browseEndpoint": ["browseId": .string(id)]]]
    }

    private static func toggle(default defaultStatus: String, toggled: String, isToggled: Bool = false, target: String? = nil) -> JSON {
        func endpoint(_ status: String) -> JSON {
            var like: [String: JSON] = ["status": .string(status)]
            like["target"] = target.map { ["videoId": .string($0)] }
            return ["likeEndpoint": .object(like)]
        }
        return ["toggleMenuServiceItemRenderer": [
            "isToggled": .bool(isToggled),
            "defaultServiceEndpoint": endpoint(defaultStatus),
            "toggledServiceEndpoint": endpoint(toggled),
        ]]
    }

    private static func panel(_ videoId: String, menu: [JSON] = [], extra: [String: JSON] = [:]) -> JSON {
        var renderer: [String: JSON] = [
            "videoId": .string(videoId),
            "title": ["runs": [["text": .string("Song \(videoId)")]]],
            "longBylineText": ["runs": [Self.link("Artist A", "UCa"), ["text": " & "], ["text": "Artist B"], ["text": " • "], ["text": "Album"]]],
            "lengthText": ["runs": [["text": "1:02:03"]]],
            "thumbnail": ["thumbnails": [["url": "//example.com/small.jpg"], ["url": "//example.com/large.jpg"]]],
            "menu": ["menuRenderer": ["items": .array(menu)]],
        ]
        renderer.merge(extra) { $1 }
        return ["playlistPanelVideoRenderer": .object(renderer)]
    }

    private static func watchNext(_ items: [JSON], continuation: String? = nil) -> JSON {
        var panel: [String: JSON] = ["contents": .array(items)]
        panel["continuations"] = continuation.map { [["nextRadioContinuationData": ["continuation": .string($0)]]] }
        return ["contents": ["singleColumnMusicWatchNextResultsRenderer": ["tabbedRenderer": ["watchNextTabbedResultsRenderer": ["tabs": [
            ["tabRenderer": ["content": ["musicQueueRenderer": ["content": ["playlistPanelRenderer": .object(panel)]]]]],
        ]]]]]]
    }

    @Test("Song metadata reads title, byline artists, duration, artwork, explicit badge and library tokens")
    func songMetadata() throws {
        let menu: [JSON] = [
            ["menuServiceItemRenderer": ["icon": ["iconType": "LIBRARY_REMOVE"], "serviceEndpoint": ["feedbackEndpoint": ["feedbackToken": "remove-token"]]]],
            Self.toggle(default: "LIKE", toggled: "INDIFFERENT"),
        ]
        let badges: JSON = [["musicInlineBadgeRenderer": ["icon": ["iconType": "MUSIC_EXPLICIT_BADGE"]]]]
        let details = try SongMetadataParser.parse(Self.watchNext([Self.panel("v1", menu: menu, extra: ["badges": badges])]), videoId: "v1")
        let song = details.song

        #expect(song.title == "Song v1")
        #expect(song.artists.map(\.name) == ["Artist A", "Artist B"])
        #expect(song.artists.first?.linkID == "UCa")
        #expect(song.duration == 3723)
        #expect(song.thumbnailURL?.absoluteString == "https://example.com/large.jpg")
        #expect(song.isExplicit == true)
        #expect(details.library?.isSaved == true)
        #expect(details.library?.tokens?.remove == "remove-token")
        #expect(details.library?.tokens?.add == nil)
        #expect(throws: YTMusicError.self) { try SongMetadataParser.parse([:], videoId: "v1") }
    }

    @Test("Toggle-based library items map add and remove tokens without using rating endpoints")
    func libraryToggle() throws {
        let toggle: JSON = ["toggleMenuServiceItemRenderer": [
            "defaultIcon": ["iconType": "LIBRARY_ADD"],
            "defaultServiceEndpoint": ["feedbackEndpoint": ["feedbackToken": "add-token"]],
            "toggledServiceEndpoint": ["feedbackEndpoint": ["feedbackToken": "remove-token"]],
        ]]
        let details = try SongMetadataParser.parse(Self.watchNext([Self.panel("v1", menu: [toggle, Self.toggle(default: "LIKE", toggled: "INDIFFERENT")])]), videoId: "v1")

        #expect(details.library?.isSaved == false)
        #expect(details.library?.tokens?.add == "add-token")
        #expect(details.library?.tokens?.remove == "remove-token")
    }

    @Test("A menu without a library item says nothing about the library")
    func libraryUnknown() throws {
        let menu = [Self.toggle(default: "LIKE", toggled: "INDIFFERENT")]
        #expect(try SongMetadataParser.parse(Self.watchNext([Self.panel("v1", menu: menu)]), videoId: "v1").library == nil)
    }

    private static func typed(_ videoId: String, _ type: String) -> JSON {
        let watch: JSON = [
            "videoId": .string(videoId),
            "watchEndpointMusicSupportedConfigs": ["watchEndpointMusicConfig": ["musicVideoType": .string(type)]],
        ]
        return Self.panel(videoId, extra: ["navigationEndpoint": ["watchEndpoint": watch]])
    }

    private static func wrapper(_ primary: JSON, counterpart: JSON? = nil) -> JSON {
        var wrapper: [String: JSON] = ["primaryRenderer": primary]
        wrapper["counterpart"] = counterpart.map { [["counterpartRenderer": $0]] }
        return ["playlistPanelVideoWrapperRenderer": .object(wrapper)]
    }

    @Test("An audio track reads its video counterpart; a video and an audio track without one have none")
    func videoCounterpart() throws {
        let atv = "MUSIC_VIDEO_TYPE_ATV"
        let omv = "MUSIC_VIDEO_TYPE_OMV"
        let song = try SongMetadataParser.parse(Self.watchNext([Self.wrapper(Self.typed("audio", atv), counterpart: Self.typed("video", omv))]), videoId: "audio").song
        #expect(song.musicVideoType == .atv)
        #expect(song.videoCounterpartId == "video")
        #expect(song.videoAvailability == .available)
        #expect(song.hasVideoContent)

        let video = try SongMetadataParser.parse(Self.watchNext([Self.wrapper(Self.typed("video", omv), counterpart: Self.typed("audio", atv))]), videoId: "video").song
        #expect(video.videoCounterpartId == nil)
        #expect(video.videoAvailability == .available)

        let audioOnly = try SongMetadataParser.parse(Self.watchNext([Self.wrapper(Self.typed("audio", atv), counterpart: Self.typed("other", atv))]), videoId: "audio").song
        #expect(audioOnly.videoCounterpartId == nil)
        #expect(audioOnly.videoAvailability == .unavailable)
        #expect(!audioOnly.hasVideoContent)

        let untyped = try SongMetadataParser.parse(Self.watchNext([Self.panel("v1")]), videoId: "v1").song
        #expect(untyped.videoAvailability == .unresolved)
    }

    @Test("Radio queues and continuations parse wrapped rows and the next token")
    func queues() {
        let wrapped: JSON = ["playlistPanelVideoWrapperRenderer": ["primaryRenderer": Self.panel("v2")]]
        let first = SongMetadataParser.queue(Self.watchNext([Self.panel("v1"), wrapped, ["automixPreviewVideoRenderer": [:]]], continuation: "radio-next"))
        #expect(first.songs.map(\.videoId) == ["v1", "v2"])
        #expect(first.continuationToken == "radio-next")

        let continuation: JSON = ["continuationContents": ["playlistPanelContinuation": ["contents": [Self.panel("v3")]]]]
        let next = SongMetadataParser.queue(continuation)
        #expect(next.songs.map(\.videoId) == ["v3"])
        #expect(next.continuationToken == nil)
        #expect(SongMetadataParser.queue([:]).songs.isEmpty)
    }

    @Test("Row-local like status prefers explicit buttons, then conclusive rating toggles for the same row")
    func likeStatus() {
        func status(_ menu: JSON, videoId: String = "v1") -> LikeStatus? {
            SongMetadataParser.likes(["queueDatas": [["content": Self.panel(videoId, extra: ["menu": ["menuRenderer": menu]])]]])[videoId]
        }
        let likeButton: JSON = ["topLevelButtons": [["likeButtonRenderer": ["likeStatus": "DISLIKE"]]], "items": [Self.toggle(default: "INDIFFERENT", toggled: "LIKE")]]

        #expect(status(likeButton) == .dislike)
        #expect(status(["items": [Self.toggle(default: "INDIFFERENT", toggled: "LIKE")]]) == .like)
        #expect(status(["items": [Self.toggle(default: "INDIFFERENT", toggled: "DISLIKE")]]) == .dislike)
        #expect(status(["items": [Self.toggle(default: "LIKE", toggled: "INDIFFERENT", isToggled: true)]]) == .like)
        #expect(status(["items": [Self.toggle(default: "LIKE", toggled: "INDIFFERENT")]]) == nil)
        #expect(status(["items": [Self.toggle(default: "INDIFFERENT", toggled: "LIKE", target: "other")]]) == nil)
        #expect(status([:]) == nil)
    }

    @Test("Playlist queue tracks fall back to the short byline and otherwise have no artist")
    func queueTracks() {
        func data(_ panel: JSON) -> JSON {
            ["queueDatas": [["content": panel]]]
        }
        let short: JSON = ["playlistPanelVideoRenderer": ["videoId": "v1", "shortBylineText": ["runs": [Self.link("Short Artist", "UCshort")]]]]
        let none: JSON = ["playlistPanelVideoRenderer": ["videoId": "v2"]]

        #expect(SongMetadataParser.queueTracks(data(Self.panel("v0"))).first?.artists.map(\.name) == ["Artist A", "Artist B"])
        #expect(SongMetadataParser.queueTracks(data(short)).first?.artists.map(\.linkID) == ["UCshort"])
        #expect(SongMetadataParser.queueTracks(data(none)).first?.artists.isEmpty == true)
    }
}
