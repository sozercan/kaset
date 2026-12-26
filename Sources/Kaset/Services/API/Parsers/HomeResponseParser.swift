import Foundation

enum HomeResponseParser {
    private struct Shelf {
        let key: String
        let items: String
        let title: [String]
    }

    private static let shelves = [
        Shelf(key: "musicCarouselShelfRenderer", items: "contents", title: ["header", "musicCarouselShelfBasicHeaderRenderer", "title"]),
        Shelf(key: "musicShelfRenderer", items: "contents", title: ["title"]),
        Shelf(key: "musicCardShelfRenderer", items: "contents", title: ["header", "musicCardShelfHeaderBasicRenderer", "title"]),
        Shelf(key: "musicImmersiveCarouselShelfRenderer", items: "contents", title: ["header", "musicCarouselShelfBasicHeaderRenderer", "title"]),
        Shelf(key: "gridRenderer", items: "items", title: ["header", "gridHeaderRenderer", "title"]),
    ]

    static func parse(_ json: JSON) -> Page<HomeSection> {
        let browse = json["contents", "singleColumnBrowseResultsRenderer", "tabs"][0]["tabRenderer", "content", "sectionListRenderer"]
        let continuation = json["continuationContents"]
        let list = browse.exists ? browse : continuation["sectionListContinuation"]
        let continued = continuation["musicShelfContinuation"]
        let shelf = Self.section(title: continued["title"].firstRunText, contents: continued["contents"].array)
        return Page(items: list["contents"].array.compactMap(Self.section) + [shelf].compactMap(\.self), next: list.nextContinuation)
    }

    static func section(_ data: JSON) -> HomeSection? {
        for shelf in self.shelves where data[shelf.key].exists {
            let renderer = data[shelf.key]
            return Self.section(
                title: renderer.at(shelf.title).firstRunText,
                contents: renderer[shelf.items].array
            )
        }
        return data["itemSectionRenderer", "contents"].array.lazy.compactMap(self.section).first
    }

    private static func section(title: String?, contents: [JSON]) -> HomeSection? {
        let items = contents.compactMap(Self.item)
        guard let first = items.first else { return nil }
        let title = title ?? String(localized: "Featured")
        let id = ParsingHelpers.stableId(title: title, components: first.id)
        return HomeSection(id: id, title: title, items: items, isChart: contents.contains(where: Self.isRanked))
    }

    private static func isRanked(_ item: JSON) -> Bool {
        item["musicResponsiveListItemRenderer", "customIndexColumn", "musicCustomIndexColumnRenderer"].exists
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
                title: renderer.flexTitle,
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
        let color = renderer["solid", "leftStripeColor"].int.map { String(format: "#%06X", $0 & 0x00FF_FFFF) }
        return .link(BrowseLink(
            title: title,
            endpoint: BrowseEndpoint(browseId: browseId, params: endpoint["params"].string),
            stripeColor: color,
            thumbnailURL: renderer["iconImage", "thumbnails"].array.last?["url"].string
                .flatMap { URL(string: ParsingHelpers.normalizeURL($0)) }
        ))
    }
}
