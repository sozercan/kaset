import Foundation

extension JSON {
    static let artistPageTypes: Set = ["MUSIC_PAGE_TYPE_ARTIST", "MUSIC_PAGE_TYPE_USER_CHANNEL", "MUSIC_PAGE_TYPE_LIBRARY_ARTIST"]

    private static let thumbnailPaths = [
        ["thumbnail", "musicThumbnailRenderer", "thumbnail", "thumbnails"],
        ["thumbnail", "croppedSquareThumbnailRenderer", "thumbnail", "thumbnails"],
        ["thumbnail", "thumbnails"],
        ["thumbnailRenderer", "musicThumbnailRenderer", "thumbnail", "thumbnails"],
        ["thumbnailRenderer", "croppedSquareThumbnailRenderer", "thumbnail", "thumbnails"],
        ["foregroundThumbnail", "musicThumbnailRenderer", "thumbnail", "thumbnails"],
        ["thumbnails"],
    ]

    func at(_ path: [String]) -> JSON {
        path.reduce(self) { $0[$1] }
    }

    var firstRunText: String? {
        self["runs"][0]["text"].string
    }

    var nonEmptyText: String? {
        self.text?.nonEmpty
    }

    var displayText: String? {
        self["simpleText"].string ?? self["content"].string ?? self["runs"].array.compactMap { $0["text"].string }.joined().nonEmpty
    }

    var firstDisplayText: String? {
        self.displayText ?? (Array(self.object.values) + self.array).lazy.compactMap(\.firstDisplayText).first
    }

    var trimmedText: String? {
        self["text"].string?.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var sectionList: [JSON] {
        self["contents", "singleColumnBrowseResultsRenderer", "tabs"][0]["tabRenderer", "content", "sectionListRenderer", "contents"].array
    }

    var watchNextTabs: [JSON] {
        self["contents", "singleColumnMusicWatchNextResultsRenderer", "tabbedRenderer", "watchNextTabbedResultsRenderer", "tabs"].array
    }

    var queuePanel: JSON {
        self.watchNextTabs.first?["tabRenderer", "content", "musicQueueRenderer", "content", "playlistPanelRenderer"] ?? .null
    }

    var nextContinuation: String? {
        self["continuations"][0]["nextContinuationData", "continuation"].string
    }

    var continuationItemToken: String? {
        self["continuationItemRenderer", "continuationEndpoint", "continuationCommand", "token"].string
    }

    var browseEndpoint: JSON {
        self["navigationEndpoint", "browseEndpoint"]
    }

    var pageType: String? {
        self["browseEndpointContextSupportedConfigs", "browseEndpointContextMusicConfig", "pageType"].string
    }

    var playEndpoint: JSON {
        self["overlay", "musicItemThumbnailOverlayRenderer", "content", "musicPlayButtonRenderer", "playNavigationEndpoint"]
    }

    var watchMusicVideoType: MusicVideoType? {
        self["watchEndpointMusicSupportedConfigs", "watchEndpointMusicConfig", "musicVideoType"].string.flatMap(MusicVideoType.init)
    }

    var itemVideoId: String? {
        self["playlistItemData", "videoId"].string
            ?? self["navigationEndpoint", "watchEndpoint", "videoId"].string
            ?? self.playEndpoint["watchEndpoint", "videoId"].string
    }

    var itemMusicVideoType: MusicVideoType? {
        self["navigationEndpoint", "watchEndpoint"].watchMusicVideoType ?? self.playEndpoint["watchEndpoint"].watchMusicVideoType
    }

    var isExplicit: Bool {
        (self["badges"].array + self["subtitleBadges"].array).contains {
            $0["musicInlineBadgeRenderer", "icon", "iconType"].string == "MUSIC_EXPLICIT_BADGE"
        }
    }

    var isPlayable: Bool {
        self["musicItemRendererDisplayPolicy"].string != "MUSIC_ITEM_RENDERER_DISPLAY_POLICY_GREY_OUT"
    }

    var thumbnailURL: URL? {
        for path in Self.thumbnailPaths {
            if let url = self.at(path).array.last(where: { $0["url"].string != nil })?["url"].string {
                return URL(string: ParsingHelpers.normalizeURL(url))
            }
        }
        return nil
    }

    func flexRuns(_ column: Int) -> [JSON] {
        self["flexColumns"][column]["musicResponsiveListItemFlexColumnRenderer", "text", "runs"].array
    }

    var titleRun: JSON {
        self.flexRuns(0).first ?? self["title", "runs"][0]
    }

    var flexTitle: String? {
        self.flexRuns(0).first?["text"].string
    }

    var flexSubtitle: String? {
        let text = self.flexRuns(1).compactMap { $0["text"].string }.joined()
        return text.isEmpty ? nil : text
    }

    var browseTarget: BrowseTarget? {
        self["browseId"].string.flatMap { BrowseTarget(browseId: $0, pageType: self.pageType) }
    }

    var albumLibraryTargetId: PlaylistID? {
        self.all("playlistId").lazy.compactMap { $0.string.flatMap { AlbumID($0).audioPlaylistID } }.first
    }

    var playlistSetVideoId: String? {
        if let id = self["playlistItemData", "playlistSetVideoId"].string, !id.isEmpty {
            return id
        }
        return self.all("playlistEditEndpoint").flatMap { $0["actions"].array }.lazy
            .filter { $0["action"].string == "ACTION_REMOVE_VIDEO" }
            .compactMap { $0["setVideoId"].string }
            .first { !$0.isEmpty }
    }

    var trackCreditsVideoId: String? {
        for item in self["menu", "menuRenderer", "items"].array {
            let endpoint = item["menuNavigationItemRenderer", "navigationEndpoint", "browseEndpoint"]
            guard endpoint.pageType == "MUSIC_PAGE_TYPE_TRACK_CREDITS",
                  let browseId = endpoint["browseId"].string, browseId.hasPrefix("MPTC")
            else { continue }
            let videoId = String(browseId.dropFirst(4))
            return videoId.isEmpty ? nil : videoId
        }
        return nil
    }

    func artist(named name: String, thumbnailURL: URL? = nil) -> Artist? {
        guard let browseId = self["browseId"].string,
              Self.artistPageTypes.contains(self.pageType ?? "") || Artist.isNavigableId(browseId)
        else { return nil }
        return Artist(id: browseId, name: name, thumbnailURL: thumbnailURL, profileKind: Artist.profileKind(forPageType: self.pageType))
    }
}
