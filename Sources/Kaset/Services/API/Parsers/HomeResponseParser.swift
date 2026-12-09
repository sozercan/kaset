import Foundation

enum HomeResponseParser {
    private struct Shelf {
        let key: String
        let items: String
        let title: [String]
        let fallback: String
    }

    private static let shelves = [
        Shelf(key: "musicCarouselShelfRenderer", items: "contents", title: ["header", "musicCarouselShelfBasicHeaderRenderer", "title"], fallback: "Unknown Section"),
        Shelf(key: "musicShelfRenderer", items: "contents", title: ["title"], fallback: "Unknown Section"),
        Shelf(key: "musicCardShelfRenderer", items: "contents", title: ["header", "musicCardShelfHeaderBasicRenderer", "title"], fallback: "Featured"),
        Shelf(key: "musicImmersiveCarouselShelfRenderer", items: "contents", title: ["header", "musicCarouselShelfBasicHeaderRenderer", "title"], fallback: "Featured"),
        Shelf(key: "gridRenderer", items: "items", title: ["header", "gridHeaderRenderer", "title"], fallback: "Charts"),
    ]

    static func parse(_ json: JSON) -> Page<HomeSection> {
        let browse = json["contents", "singleColumnBrowseResultsRenderer", "tabs"][0]["tabRenderer", "content", "sectionListRenderer"]
        let continuation = json["continuationContents"]
        let list = browse.exists ? browse : continuation["sectionListContinuation"]
        let shelf = Self.section(continuation["musicShelfContinuation"], fallback: "Unknown Section")
        return Page(items: list["contents"].array.compactMap(Self.section) + [shelf].compactMap(\.self), next: list.nextContinuation)
    }

    static func section(_ data: JSON) -> HomeSection? {
        for shelf in self.shelves where data[shelf.key].exists {
            let renderer = data[shelf.key]
            return Self.section(
                title: renderer.at(shelf.title).firstRunText ?? shelf.fallback,
                items: renderer[shelf.items].array.compactMap(Self.item)
            )
        }
        return data["itemSectionRenderer", "contents"].array.lazy.compactMap(self.section).first
    }

    private static func section(_ renderer: JSON, fallback: String) -> HomeSection? {
        guard renderer.exists else { return nil }
        return self.section(title: renderer["title"].firstRunText ?? fallback, items: renderer["contents"].array.compactMap(self.item))
    }

    private static func section(title: String, items: [HomeSectionItem]) -> HomeSection? {
        guard let first = items.first else { return nil }
        let id = ParsingHelpers.stableId(title: title, components: first.browseId ?? first.videoId ?? "")
        return HomeSection(id: id, title: title, items: items, isChart: ParsingHelpers.isChartSection(title))
    }

    static func item(_ data: JSON) -> HomeSectionItem? {
        if case let renderer = data["musicTwoRowItemRenderer"], renderer.exists {
            return self.twoRowItem(renderer)
        }
        if case let renderer = data["musicResponsiveListItemRenderer"], renderer.exists {
            if let song = MusicItemParser.song(responsive: renderer) {
                return .song(song)
            }
            return MusicItemParser.browseItem(
                renderer.browseEndpoint,
                title: renderer.flexTitle ?? "Unknown",
                renderer: renderer,
                artists: MusicItemParser.flexArtists(renderer)
            )
        }
        return Self.navigationButton(data["musicNavigationButtonRenderer"])
    }

    private static func twoRowItem(_ renderer: JSON) -> HomeSectionItem? {
        guard let title = renderer["title"].firstRunText else { return nil }
        if let videoId = renderer["navigationEndpoint", "watchEndpoint", "videoId"].string {
            return .song(Song(
                id: videoId,
                title: title,
                artists: MusicItemParser.subtitleArtists(renderer),
                thumbnailURL: renderer.thumbnailURL,
                videoId: videoId,
                musicVideoType: renderer.itemMusicVideoType,
                isExplicit: renderer.isExplicit
            ))
        }
        return MusicItemParser.browseItem(
            renderer.browseEndpoint,
            title: title,
            renderer: renderer,
            artists: MusicItemParser.subtitleArtists(renderer)
        )
    }

    private static func navigationButton(_ renderer: JSON) -> HomeSectionItem? {
        let endpoint = renderer["clickCommand", "browseEndpoint"]
        guard let title = renderer["buttonText"].firstRunText, let browseId = endpoint["browseId"].string else { return nil }
        let params = endpoint["params"].string
        let color = renderer["solid", "leftStripeColor"].int.map { String(format: "#%06X", $0 & 0x00FF_FFFF) }
        return .playlist(Playlist(
            id: params.map { "\(browseId)_\($0)" } ?? browseId,
            title: title,
            description: color,
            thumbnailURL: renderer["iconImage", "thumbnails"].array.last?["url"].string
                .flatMap { URL(string: ParsingHelpers.normalizeURL($0)) },
            trackCount: nil,
            moodCategoryEndpoint: MoodCategory.isMoodCategory(browseId) ? MoodCategoryEndpoint(browseId: browseId, params: params) : nil
        ))
    }
}
