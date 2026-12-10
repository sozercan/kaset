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
        let song = try SongMetadataParser.parse(Self.watchNext([Self.panel("v1", menu: menu, extra: ["badges": badges])]), videoId: "v1")

        #expect(song.title == "Song v1")
        #expect(song.artists.map(\.name) == ["Artist A", "Artist B"])
        #expect(song.artists.first?.id == "UCa")
        #expect(song.duration == 3723)
        #expect(song.thumbnailURL?.absoluteString == "https://example.com/large.jpg")
        #expect(song.isExplicit == true)
        #expect(song.isInLibrary == true)
        #expect(song.feedbackTokens?.remove == "remove-token")
        #expect(song.feedbackTokens?.add == nil)
        #expect(throws: YTMusicError.self) { try SongMetadataParser.parse([:], videoId: "v1") }
    }

    @Test("Toggle-based library items map add and remove tokens without using rating endpoints")
    func libraryToggle() throws {
        let toggle: JSON = ["toggleMenuServiceItemRenderer": [
            "defaultIcon": ["iconType": "LIBRARY_ADD"],
            "defaultServiceEndpoint": ["feedbackEndpoint": ["feedbackToken": "add-token"]],
            "toggledServiceEndpoint": ["feedbackEndpoint": ["feedbackToken": "remove-token"]],
        ]]
        let song = try SongMetadataParser.parse(Self.watchNext([Self.panel("v1", menu: [toggle, Self.toggle(default: "LIKE", toggled: "INDIFFERENT")])]), videoId: "v1")

        #expect(song.isInLibrary == false)
        #expect(song.feedbackTokens?.add == "add-token")
        #expect(song.feedbackTokens?.remove == "remove-token")
    }

    private static func counterpart(_ videoId: String, type: String) -> JSON {
        let watch: JSON = ["watchEndpointMusicSupportedConfigs": ["watchEndpointMusicConfig": ["musicVideoType": .string(type)]]]
        return ["counterpartRenderer": Self.panel(videoId, extra: ["navigationEndpoint": ["watchEndpoint": watch]])]
    }

    @Test("A track with a linked official music video has video even when it is an audio track")
    func linkedMusicVideo() throws {
        let audio: JSON = ["watchEndpoint": ["watchEndpointMusicSupportedConfigs": ["watchEndpointMusicConfig": ["musicVideoType": "MUSIC_VIDEO_TYPE_ATV"]]]]
        let linked: JSON = ["playlistPanelVideoWrapperRenderer": [
            "primaryRenderer": Self.panel("atv", extra: ["navigationEndpoint": audio]),
            "counterpart": [Self.counterpart("omv", type: "MUSIC_VIDEO_TYPE_OMV")],
        ]]
        let song = try SongMetadataParser.parse(Self.watchNext([linked]), videoId: "atv")
        #expect(song.musicVideoType == .atv)
        #expect(song.hasVideo == true)
        #expect(song.hasVideoContent)

        let plain = try SongMetadataParser.parse(Self.watchNext([Self.panel("atv", extra: ["navigationEndpoint": audio])]), videoId: "atv")
        #expect(plain.hasVideo == false)
        #expect(!plain.hasVideoContent)

        let audioOnlyCounterpart: JSON = ["playlistPanelVideoWrapperRenderer": [
            "primaryRenderer": Self.panel("omv"), "counterpart": [Self.counterpart("atv", type: "MUSIC_VIDEO_TYPE_ATV")],
        ]]
        let queue = SongMetadataParser.queue(Self.watchNext([linked, audioOnlyCounterpart, Self.panel("plain")]))
        #expect(queue.songs.map(\.hasVideo) == [true, false, false])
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
            MusicItemParser.panelSong(MusicItemParser.panelRenderer(Self.panel(videoId, extra: ["menu": ["menuRenderer": menu]])))?.likeStatus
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

    @Test("Playlist queue tracks fall back to the short byline and the unknown artist")
    func queueTracks() {
        func data(_ panel: JSON) -> JSON {
            ["queueDatas": [["content": panel]]]
        }
        let short: JSON = ["playlistPanelVideoRenderer": ["videoId": "v1", "shortBylineText": ["runs": [Self.link("Short Artist", "UCshort")]]]]
        let none: JSON = ["playlistPanelVideoRenderer": ["videoId": "v2"]]

        #expect(SongMetadataParser.queueTracks(data(Self.panel("v0"))).first?.artists.map(\.name) == ["Artist A", "Artist B"])
        #expect(SongMetadataParser.queueTracks(data(short)).first?.artists.map(\.id) == ["UCshort"])
        #expect(SongMetadataParser.queueTracks(data(none)).first?.artists.map(\.name) == ["Unknown Artist"])
    }
}
