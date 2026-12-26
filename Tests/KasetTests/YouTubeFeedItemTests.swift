import Foundation
import Testing
@testable import Kaset

@Suite("YouTube feed items", .tags(.parser))
struct YouTubeFeedItemTests {
    static func video(_ id: String) -> JSON {
        ["videoRenderer": [
            "videoId": .string(id), "title": ["runs": [["text": .string("Video \(id)")]]],
            "navigationEndpoint": ["watchEndpoint": ["videoId": .string(id)]],
        ]]
    }

    static func short(_ id: String) -> JSON {
        ["videoRenderer": [
            "videoId": .string(id), "title": ["runs": [["text": .string("Short \(id)")]]],
            "ownerText": ["runs": [["text": "Channel"]]], "shortViewCountText": ["simpleText": "1M views"],
            "navigationEndpoint": ["reelWatchEndpoint": ["videoId": .string(id)]],
        ]]
    }

    static func search(_ items: [JSON]) -> JSON {
        ["contents": ["twoColumnSearchResultsRenderer": ["primaryContents": ["sectionListRenderer": ["contents": [
            ["itemSectionRenderer": ["contents": .array(items)]],
        ]]]]]]
    }

    private static func playlist(_ id: String, icon: String) -> JSON {
        ["lockupViewModel": [
            "contentType": "LOCKUP_CONTENT_TYPE_PLAYLIST", "contentId": .string(id),
            "contentImage": ["collectionThumbnailViewModel": ["primaryThumbnail": ["thumbnailViewModel": ["overlays": [
                ["thumbnailOverlayBadgeViewModel": ["thumbnailBadges": [["thumbnailBadgeViewModel": [
                    "icon": ["sources": [["clientResource": ["imageName": .string(icon)]]]], "text": "ミックスリスト",
                ]]]]],
            ]]]]],
            "metadata": ["lockupMetadataViewModel": ["title": ["content": "Title"]]],
            "rendererContext": ["commandContext": ["onTap": ["innertubeCommand": ["watchEndpoint": ["videoId": "first"]]]]],
        ]]
    }

    @Test("Shorts are their own search results, with the details a Shorts page shows")
    func shortsInSearch() {
        let response = YouTubeFeedParser.search(Self.search([Self.short("s1"), Self.video("v1")]))
        #expect(response.videos.map(\.videoId) == ["v1"])
        #expect(response.shorts == [YouTubeShort(videoId: "s1", title: "Short s1", channelName: "Channel", viewCountText: "1M views")])
        #expect(!response.isEmpty)
    }

    @Test("A mix opens its first video because YouTube has no page for it; other playlists open their page")
    func playlistRoutes() {
        let response = YouTubeFeedParser.search(Self.search([
            Self.playlist("RDfirst", icon: "MIX"), Self.playlist("PLother", icon: "PLAYLISTS"), Self.playlist("WL", icon: "PLAYLISTS"),
        ]))
        #expect(response.playlists.map(YouTubeRoute.init) == [
            .watch(.init(videoId: "first")), .playlist(.list(id: "PLother")), .playlist(.watchLater),
        ])
    }

    @Test("System playlists keep one reference whichever way they are reached")
    func systemPlaylists() {
        #expect(YouTubePlaylistReference(playlistId: "LL") == .liked)
        #expect(YouTubePlaylistReference.watchLater.browseId == "VLWL")
        #expect(YouTubePlaylistReference(playlistId: "PL1").browseId == "VLPL1")
    }
}
