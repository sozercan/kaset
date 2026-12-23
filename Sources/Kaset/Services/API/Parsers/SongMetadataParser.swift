import Foundation

enum SongMetadataParser {
    private static let addIcons: Set = ["LIBRARY_ADD", "BOOKMARK_BORDER"]
    private static let removeIcons: Set = ["LIBRARY_REMOVE", "BOOKMARK"]

    static func parse(_ json: JSON, videoId: String) throws -> SongDetails {
        let item = json.queuePanel["contents"][0]
        let panel = MusicItemParser.panelRenderer(item)
        guard var song = MusicItemParser.panelSong(panel, videoId: videoId) else {
            throw YTMusicError.parseError(message: "Failed to parse song metadata for \(videoId)")
        }
        song.musicVideoType = panel["navigationEndpoint", "watchEndpoint"].watchMusicVideoType
        if let type = song.musicVideoType {
            song.videoCounterpartId = type == .atv ? Self.videoCounterpartId(item) : nil
            song.videoAvailability = VideoAvailability(type.hasVideoContent || song.videoCounterpartId != nil)
        }
        var library: SongLibraryState?
        for item in panel["menu", "menuRenderer", "items"].array {
            Self.applyServiceItem(item["menuServiceItemRenderer"], to: &library)
            Self.applyToggleItem(item["toggleMenuServiceItemRenderer"], to: &library)
        }
        return SongDetails(song: song, likeStatus: Self.likeStatus(panel), library: library)
    }

    private static func videoCounterpartId(_ item: JSON) -> String? {
        item["playlistPanelVideoWrapperRenderer", "counterpart"].array.lazy.compactMap { counterpart -> String? in
            let renderer = counterpart["counterpartRenderer", "playlistPanelVideoRenderer"]
            guard renderer["navigationEndpoint", "watchEndpoint"].watchMusicVideoType?.hasVideoContent == true else { return nil }
            return renderer["videoId"].string
        }.first
    }

    private static func queueSource(_ json: JSON) -> JSON {
        let panel = json.queuePanel
        return panel.exists ? panel : json["continuationContents", "playlistPanelContinuation"]
    }

    static func likes(_ json: JSON) -> [String: LikeStatus] {
        let items = Self.queueSource(json)["contents"].array + json["queueDatas"].array.map { $0["content"] }
        let likes = items.map(MusicItemParser.panelRenderer).compactMap { panel in
            panel["videoId"].string.flatMap { id in Self.likeStatus(panel).map { (id, $0) } }
        }
        return Dictionary(likes) { first, _ in first }
    }

    static func queue(_ json: JSON) -> RadioQueueResult {
        let source = Self.queueSource(json)
        return RadioQueueResult(
            songs: source["contents"].array.compactMap { MusicItemParser.panelSong(MusicItemParser.panelRenderer($0)) },
            continuationToken: source["continuations"][0]["nextRadioContinuationData", "continuation"].string
        )
    }

    static func queueTracks(_ json: JSON) -> [Song] {
        json["queueDatas"].array.compactMap { data in
            let panel = MusicItemParser.panelRenderer(data["content"])
            guard let song = MusicItemParser.panelSong(panel), song.artists.isEmpty else {
                return MusicItemParser.panelSong(panel)
            }
            let run = panel["shortBylineText", "runs"][0]
            let credit = run["text"].string.map { run.browseEndpoint.credit(named: $0) ?? .text($0) }
            return song.replacingDisplayMetadata(title: song.title, artists: [credit].compactMap(\.self), thumbnailURL: song.thumbnailURL)
        }
    }

    static func likeStatus(_ panel: JSON) -> LikeStatus? {
        let menu = panel["menu", "menuRenderer"]
        let direct = menu["topLevelButtons"].array.lazy.compactMap { $0["likeButtonRenderer", "likeStatus"].string.flatMap(LikeStatus.init) }
        return direct.first ?? menu["items"].array.lazy.compactMap {
            Self.toggledLikeStatus($0["toggleMenuServiceItemRenderer"], videoId: panel["videoId"].string)
        }.first
    }

    private static func toggledLikeStatus(_ toggle: JSON, videoId: String?) -> LikeStatus? {
        let isToggled = toggle["isToggled"].bool == true
        let active = toggle[isToggled ? "toggledServiceEndpoint" : "defaultServiceEndpoint", "likeEndpoint"]
        let inactive = toggle[isToggled ? "defaultServiceEndpoint" : "toggledServiceEndpoint", "likeEndpoint"]
        guard active["status"].string == LikeStatus.indifferent.rawValue else { return nil }
        if let target = active["target", "videoId"].string, let videoId, target != videoId {
            return nil
        }
        return inactive["status"].string == LikeStatus.dislike.rawValue ? .dislike : .like
    }

    private static func applyServiceItem(_ service: JSON, to library: inout SongLibraryState?) {
        guard let icon = service["icon", "iconType"].string else { return }
        let token = service["serviceEndpoint", "feedbackEndpoint", "feedbackToken"].string
        if Self.addIcons.contains(icon) {
            library = SongLibraryState(isSaved: library?.isSaved ?? false, tokens: token.map { FeedbackTokens(add: $0, remove: nil) } ?? library?.tokens)
        } else if Self.removeIcons.contains(icon) {
            library = SongLibraryState(isSaved: true, tokens: token.map { FeedbackTokens(add: nil, remove: $0) } ?? library?.tokens)
        }
    }

    private static func applyToggleItem(_ toggle: JSON, to library: inout SongLibraryState?) {
        let hasLikeEndpoint = toggle["defaultServiceEndpoint", "likeEndpoint"].exists || toggle["toggledServiceEndpoint", "likeEndpoint"].exists
        guard !hasLikeEndpoint, let icon = toggle["defaultIcon", "iconType"].string else { return }
        let defaultToken = toggle["defaultServiceEndpoint", "feedbackEndpoint", "feedbackToken"].string
        let toggledToken = toggle["toggledServiceEndpoint", "feedbackEndpoint", "feedbackToken"].string
        if Self.addIcons.contains(icon) {
            library = SongLibraryState(isSaved: library?.isSaved ?? false, tokens: FeedbackTokens(add: defaultToken, remove: toggledToken))
        } else if Self.removeIcons.contains(icon) {
            library = SongLibraryState(isSaved: true, tokens: FeedbackTokens(add: toggledToken, remove: defaultToken))
        }
    }
}
