import Foundation

enum PodcastParser {
    static func parseDiscovery(_ json: JSON) -> Page<PodcastSection> {
        let browse = json["contents", "singleColumnBrowseResultsRenderer", "tabs"][0]["tabRenderer", "content", "sectionListRenderer"]
        let continuation = json["continuationContents"]
        let list = browse.exists ? browse : continuation["sectionListContinuation"]
        let more = Self.section(title: "More", items: continuation["musicCarouselShelfContinuation", "contents"].array)
        return Page(items: list["contents"].array.compactMap(Self.section) + [more].compactMap(\.self), next: list.nextContinuation)
    }

    static func parseShowDetail(_ json: JSON, showId: String) -> PodcastShowDetail {
        let twoColumn = json["contents", "twoColumnBrowseResultsRenderer"]
        let responsiveHeaders = twoColumn["tabs"][0]["tabRenderer", "content", "sectionListRenderer", "contents"].array
            .map { $0["musicResponsiveHeaderRenderer"] }
            .filter(\.exists)
        let headers = Array(([json["header", "musicDetailHeaderRenderer"]] + responsiveHeaders).filter(\.exists).reversed())
        let primary = Self.shelves(twoColumn["secondaryContents", "sectionListRenderer", "contents"].array)
        let fallback = primary.episodes.isEmpty ? Self.shelves(json.sectionList) : (episodes: [], tokens: [])
        let episodes = primary.episodes + fallback.episodes
        let show = PodcastShow(
            id: showId,
            title: headers.lazy.compactMap { $0["title"].firstRunText }.first ?? "",
            author: headers.lazy.compactMap { $0["subtitle"].nonEmptyText }.first,
            description: headers.lazy.compactMap { $0["description"].text }.first,
            thumbnailURL: headers.lazy.compactMap(\.thumbnailURL).first,
            episodeCount: episodes.count
        )
        let isSubscribed = responsiveHeaders.reversed().lazy.compactMap {
            $0["buttons"].array.lazy.compactMap { $0["toggleButtonRenderer", "isToggled"].bool }.first
        }.first
        return PodcastShowDetail(
            show: show,
            episodes: episodes,
            continuationToken: primary.tokens.last ?? fallback.tokens.first,
            isSubscribed: isSubscribed ?? false
        )
    }

    static func parseEpisodesContinuation(_ json: JSON) -> PodcastEpisodesContinuation {
        let shelf = json["continuationContents", "musicShelfContinuation"]
        return PodcastEpisodesContinuation(episodes: Self.episodes(shelf["contents"].array), continuationToken: shelf.nextContinuation)
    }

    private static func shelves(_ sections: [JSON]) -> (episodes: [PodcastEpisode], tokens: [String]) {
        let shelves = sections.map { $0["musicShelfRenderer"] }.filter { $0["contents"].exists }
        return (shelves.flatMap { Self.episodes($0["contents"].array) }, shelves.compactMap(\.nextContinuation))
    }

    private static func episodes(_ items: [JSON]) -> [PodcastEpisode] {
        items.compactMap { item in
            guard case let .episode(episode) = Self.item(item) else { return nil }
            return episode
        }
    }

    private static func section(_ data: JSON) -> PodcastSection? {
        if case let carousel = data["musicCarouselShelfRenderer"], carousel.exists {
            let title = carousel["header", "musicCarouselShelfBasicHeaderRenderer", "title"].firstRunText ?? "Podcasts"
            return carousel["contents"].exists ? Self.section(title: title, items: carousel["contents"].array) : nil
        }
        if case let shelf = data["musicShelfRenderer"], shelf.exists {
            return shelf["contents"].exists ? Self.section(title: shelf["title"].firstRunText ?? "Podcasts", items: shelf["contents"].array) : nil
        }
        return data["itemSectionRenderer", "contents"].array.lazy.compactMap(Self.section).first
    }

    private static func section(title: String, items: [JSON]) -> PodcastSection? {
        let parsed = items.compactMap(Self.item)
        guard let first = parsed.first else { return nil }
        return PodcastSection(id: ParsingHelpers.stableId(title: title, components: first.id), title: title, items: parsed)
    }

    private static func item(_ data: JSON) -> PodcastSectionItem? {
        if case let renderer = data["musicTwoRowItemRenderer"], renderer.exists {
            return self.twoRowItem(renderer)
        }
        if case let renderer = data["musicMultiRowListItemRenderer"], renderer.exists {
            return Self.multiRowItem(renderer)
        }
        let renderer = data["musicResponsiveListItemRenderer"]
        if let videoId = renderer.itemVideoId {
            return .episode(Self.episode(id: videoId, title: renderer.flexTitle ?? "Unknown Episode", showTitle: renderer.flexSubtitle, renderer: renderer))
        }
        guard let browseId = renderer.browseEndpoint["browseId"].string, browseId.hasPrefix("MPSPP") else { return nil }
        return .show(PodcastShow(
            id: browseId,
            title: renderer.flexTitle ?? "Unknown Show",
            author: renderer.flexSubtitle,
            description: nil,
            thumbnailURL: renderer.thumbnailURL,
            episodeCount: nil
        ))
    }

    private static func twoRowItem(_ renderer: JSON) -> PodcastSectionItem? {
        guard let title = renderer["title"].firstRunText, let browseId = renderer.browseEndpoint["browseId"].string else { return nil }
        let subtitle = renderer["subtitle"].nonEmptyText
        if browseId.hasPrefix("MPSPP") {
            return .show(PodcastShow(id: browseId, title: title, author: subtitle, description: nil, thumbnailURL: renderer.thumbnailURL, episodeCount: nil))
        }
        return renderer["navigationEndpoint", "watchEndpoint", "videoId"].string.map {
            .episode(Self.episode(id: $0, title: title, showTitle: subtitle, renderer: renderer))
        }
    }

    private static func episode(id: String, title: String, showTitle: String?, renderer: JSON) -> PodcastEpisode {
        PodcastEpisode(
            id: id,
            title: title,
            showTitle: showTitle,
            showBrowseId: nil,
            description: nil,
            thumbnailURL: renderer.thumbnailURL,
            publishedDate: nil,
            duration: nil,
            durationSeconds: nil,
            playbackProgress: 0,
            isPlayed: false
        )
    }

    private static func multiRowItem(_ renderer: JSON) -> PodcastSectionItem? {
        guard let videoId = renderer["onTap", "watchEndpoint", "videoId"].string else { return nil }
        let duration = renderer["durationText"].firstRunText
        let playback = Self.playback(renderer)
        return .episode(PodcastEpisode(
            id: videoId,
            title: renderer["title"].firstRunText ?? "Unknown Episode",
            showTitle: renderer["subtitle"].firstRunText,
            showBrowseId: renderer["subtitle", "runs"].array.lazy
                .compactMap { $0.browseEndpoint["browseId"].string }
                .first { $0.hasPrefix("MPSPP") },
            description: renderer["description"].text,
            thumbnailURL: renderer.thumbnailURL,
            publishedDate: renderer["publishedTimeText"].firstRunText,
            duration: duration,
            durationSeconds: duration.flatMap(Self.durationSeconds),
            playbackProgress: playback.progress,
            isPlayed: playback.isPlayed
        ))
    }

    private static func playback(_ data: JSON) -> (progress: Double, isPlayed: Bool) {
        let node = data["playbackProgress"]
        let renderer = node["musicPlaybackProgressRenderer"].exists ? node["musicPlaybackProgressRenderer"] : node
        let percentage = renderer["playbackProgressPercentage"].int
        let progress = percentage.map { Double($0) / 100 } ?? 0
        let isPlayed = (percentage ?? 0) >= 95
        if let explicit = data["isPlayed"].bool ?? renderer["isPlayed"].bool {
            return (explicit ? 1 : progress, explicit)
        }
        if let state = data["playbackState"].string ?? renderer["playbackState"].string {
            return isPlayed || !["PLAYBACK_STATE_PLAYED", "PLAYED"].contains(state) ? (progress, isPlayed) : (1, true)
        }
        let playedText = data["playedText"].firstRunText?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return percentage == nil && node.object.isEmpty && !playedText.isEmpty ? (1, true) : (progress, isPlayed)
    }

    private static func durationSeconds(_ text: String) -> Int? {
        if text.hasSuffix(" min"), let minutes = Int(text.dropLast(4)) {
            return minutes * 60
        }
        return ParsingHelpers.parseDuration(text).map(Int.init)
    }
}
