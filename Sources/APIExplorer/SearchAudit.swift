import Foundation
import MusicCatalog

enum SearchAudit {
    enum Context {
        case automatic
        case firstPage
        case continuation
    }

    struct FilterProbe: Hashable {
        let label: String
        let query: String
        let params: String
    }

    static let kasetFilterLabels: Set<String> = [
        "Albums", "Artists", "Community playlists", "Episodes", "Featured playlists", "Playlists",
        "Podcasts", "Profiles", "Songs", "Videos",
    ]

    static func filterProbes(_ json: JSON) -> [FilterProbe] {
        var seen = Set<FilterProbe>()
        return json.values("chipCloudChipRenderer").compactMap { chip in
            let search = chip["navigationEndpoint", "searchEndpoint"]
            guard let label = chip["text"].text, let query = search["query"].string, let params = search["params"].string else { return nil }
            let probe = FilterProbe(label: terminalSafe(label), query: query, params: params)
            return seen.insert(probe).inserted ? probe : nil
        }
    }

    static func continuationToken(_ json: JSON) -> String? {
        let renderers = ["musicShelfRenderer", "musicShelfContinuation", "sectionListRenderer"].flatMap(json.values)
        let data = renderers.flatMap { $0["continuations"].array }.flatMap { [$0["nextContinuationData"], $0["reloadContinuationData"]] }
        return (data.map { $0["continuation"] } + json.values("continuationItemRenderer").map { $0["continuationEndpoint", "continuationCommand", "token"] })
            .lazy.compactMap(\.nonEmptyString).first
    }

    static func actionGroups(_ json: JSON) -> [(envelope: String, command: String, items: [JSON])] {
        ["onResponseReceivedCommands", "onResponseReceivedActions", "onResponseReceivedEndpoints"].flatMap { envelope in
            json[envelope].array.flatMap { action in
                ["appendContinuationItemsAction", "reloadContinuationItemsCommand"].compactMap { command in
                    guard case let .array(items) = action[command, "continuationItems"] else { return nil }
                    return (envelope, command, items)
                }
            }
        }
    }

    static func summary(_ json: JSON, sampleLimit: Int = 6, context: Context = .automatic) -> String {
        let shape = Shape(json)
        guard shape.isRecognized(context) else { return "" }
        let rows = shape.rows.map(Row.init)
        let cards = shape.cards.map(Card.init)
        let nestedCardItems = shape.cards.reduce(0) { $0 + $1["contents"].array.count }
        let resultSections = shape.itemSections.count { $0["contents"].array.contains(where: Shape.containsResult) }
        let sectionContinuations = json.values("sectionListRenderer").reduce(0) { $0 + $1["continuations"].array.count }
        let shelfContinuations = shape.shelves.reduce(0) { $0 + $1["continuations"].array.count }
        let overlayOnly = rows.count { $0.video.map(\.label) == ["overlay"] }
        let unaddressable = rows.count { $0.video.isEmpty && $0.browse.isEmpty }
        let other = "two-row=\(shape.twoRow.count), multi-row=\(shape.multiRow.count)"
        let cardVideo = cards.filter { !$0.video.isEmpty }
        let cardTypes = Section.tally(cards.flatMap { Set($0.video.compactMap { Self.videoType($0.endpoint) }) }.filter { !$0.isEmpty })
        let lines: [String?] = [
            "Layout: tabbed=\(shape.tabbed ? 1 : 0), item sections=\(shape.itemSections.count), card shelves=\(shape.cards.count), music shelves=\(shape.shelves.count), shelf continuations=\(shape.shelfContinuations.count)",
            nestedCardItems > 0 ? "Nested top-card items: \(nestedCardItems)" : nil,
            shape.twoRow.isEmpty && shape.multiRow.isEmpty ? nil : "Other search items: \(other)",
            shape.messages > 0 ? "Message renderers: \(shape.messages)" : nil,
            "Responsive rows: \(rows.count) (\(Section.counts(Section.tally(rows.map(\.type)))))",
            "Video ID paths: \(Section.counts(Section.tally(rows.flatMap { $0.video.map(\.label) })))",
            Self.optional("Row music video types", Section.tally(rows.flatMap(\.videoTypes))),
            "Browse paths: \(Section.counts(Section.tally(rows.flatMap { $0.browse.map(\.label) })))",
            Self.optional("Browse page types", Section.tally(rows.flatMap { Set($0.browse.map { Self.pageType($0.endpoint) ?? "unknown" }) })),
            "Top cards: watch=\(cardVideo.count), browse=\(cards.count { !$0.browse.isEmpty }), unknown=\(cards.count { $0.video.isEmpty && $0.browse.isEmpty })",
            Self.optional("Top-card video paths", Section.tally(cards.flatMap { $0.video.map(\.label) })),
            Self.optional("Top-card browse paths", Section.tally(cards.flatMap { $0.browse.map(\.label) })),
            Self.optional("Top-card music video types", cardTypes),
            "Continuations: section list=\(sectionContinuations), music shelf=\(shelfContinuations), shelf continuation=\(shape.shelfContinuations.reduce(0) { $0 + $1["continuations"].array.count }), continuation items=\(json.values("continuationItemRenderer").count), followable=\(Self.continuationToken(json) == nil ? "no" : "yes")",
            shape.chips.isEmpty ? nil : "Live filter chips: \(shape.chips.map(\.label).joined(separator: ", "))",
        ] + shape.coverage
        let warnings: [String?] = [
            resultSections > 0 ? "result rows are nested in \(resultSections) itemSectionRenderer wrapper(s)" : nil,
            cardVideo.isEmpty ? nil : "top cards use watchEndpoint",
            overlayOnly > 0 ? "\(overlayOnly) row(s) expose a video ID only through the overlay" : nil,
            shelfContinuations > 0 && sectionContinuations == 0 ? "first-page continuation token is stored on musicShelfRenderer" : nil,
            unaddressable > 0 ? "\(unaddressable) row(s) have no recognized watch or browse destination" : nil,
            shape.twoRow.isEmpty && shape.multiRow.isEmpty ? nil : "search includes non-responsive item renderers that need separate parsing",
            nestedCardItems > 0 ? "top cards contain \(nestedCardItems) nested item(s)" : nil,
        ]
        var output = "\n🔎 Search response audit:\n" + lines.compactMap { $0.map { "  • \($0)\n" } }.joined()
        output += warnings.compactMap { $0.map { "  ⚠️ \($0)\n" } }.joined()
        if sampleLimit > 0, !rows.isEmpty {
            output += "  • Sample rows:\n" + rows.prefix(sampleLimit).map { "    - \($0.sample)\n" }.joined()
            output += rows.count > sampleLimit ? "    - … and \(rows.count - sampleLimit) more\n" : ""
        }
        if sampleLimit > 0, !cards.isEmpty {
            output += "  • Top-card samples:\n" + cards.prefix(sampleLimit).map { "    - \($0.sample)\n" }.joined()
        }
        return output
    }

    private static func optional(_ title: String, _ counts: [String: Int]) -> String? {
        counts.isEmpty ? nil : "\(title): \(Section.counts(counts))"
    }

    static func titleRun(_ renderer: JSON) -> JSON {
        renderer["flexColumns"][0]["musicResponsiveListItemFlexColumnRenderer", "text", "runs"][0]
    }

    static func play(_ overlay: JSON) -> JSON {
        overlay["musicItemThumbnailOverlayRenderer", "content", "musicPlayButtonRenderer", "playNavigationEndpoint"]
    }

    static func innertube(_ endpoint: JSON) -> JSON {
        guard case .object = endpoint else { return .null }
        return endpoint["innertubeCommand"].exists ? endpoint["innertubeCommand"] : endpoint
    }

    static func videoID(_ endpoint: JSON) -> String? {
        endpoint["watchEndpoint", "videoId"].nonEmptyString
    }

    static func videoType(_ endpoint: JSON) -> String? {
        endpoint["watchEndpoint", "watchEndpointMusicSupportedConfigs", "watchEndpointMusicConfig", "musicVideoType"].string.map(terminalSafe)
    }

    static func pageType(_ browse: JSON) -> String? {
        browse["browseEndpointContextSupportedConfigs", "browseEndpointContextMusicConfig", "pageType"].string.map(terminalSafe)
    }
}

private typealias Source = (label: String, endpoint: JSON)

private struct Row {
    let type: String
    let title: String
    let video: [Source]
    let browse: [Source]
    let videoTypes: [String]

    init(_ row: JSON) {
        let endpoints: [Source] = [
            ("rowNavigation", row["navigationEndpoint"]),
            ("titleRun", SearchAudit.titleRun(row)["navigationEndpoint"]),
            ("overlay", SearchAudit.play(row["overlay"])),
        ]
        let itemData: [Source] = row["playlistItemData", "videoId"].nonEmptyString == nil ? [] : [("playlistItemData", .null)]
        self.video = itemData + endpoints.filter { SearchAudit.videoID($0.endpoint) != nil }
        self.browse = endpoints.prefix(2).compactMap { source in
            guard case .object = source.endpoint["browseEndpoint"] else { return nil }
            return (source.label, source.endpoint["browseEndpoint"])
        }
        self.videoTypes = Set(endpoints.compactMap { SearchAudit.videoType($0.endpoint) }).sorted()
        self.title = terminalSafe(SearchAudit.titleRun(row)["text"].string ?? "Untitled")
        let typeRun = row["flexColumns"][1]["musicResponsiveListItemFlexColumnRenderer", "text", "runs"][0]
        let candidate = typeRun["text"].string.map(terminalSafe)
        let known: Set = ["Album", "Artist", "Audiobook", "Episode", "Playlist", "Podcast", "Profile", "Song", "Video"]
        self.type = switch candidate {
        case nil: "Unlabeled"
        case "Single", "EP": "Album"
        case let type? where known.contains(type): type
        case let type?: typeRun["navigationEndpoint"].exists ? "Unlabeled" : "Unknown(\(type))"
        }
    }

    var sample: String {
        let destination = if !self.video.isEmpty {
            "video via \(self.video.map(\.label).joined(separator: "+"))"
        } else if let browse = self.browse.first {
            "browse via \(browse.label) (\(SearchAudit.pageType(browse.endpoint) ?? "unknown"))"
        } else {
            "no destination"
        }
        return "[\(self.type)] \(self.title) — \(destination)"
    }
}

private struct Card {
    let video: [Source]
    let browse: [Source]
    let title: String
    let subtitle: String?

    init(_ card: JSON) {
        let endpoints: [Source] = [
            ("titleRun", SearchAudit.innertube(card["title", "runs"][0]["navigationEndpoint"])),
            ("cardNavigation", SearchAudit.innertube(card["navigationEndpoint"])),
            ("onTap", SearchAudit.innertube(card["onTap"])),
            ("thumbnailOverlay", SearchAudit.play(card["thumbnailOverlay"])),
            ("overlay", SearchAudit.play(card["overlay"])),
        ]
        self.video = endpoints.filter { SearchAudit.videoID($0.endpoint) != nil }
        self.browse = endpoints.filter { $0.endpoint["browseEndpoint"].object.isEmpty == false }
        self.title = terminalSafe(card["title"].text ?? "Untitled")
        self.subtitle = card["subtitle"].text.map(terminalSafe)
    }

    var sample: String {
        let destination = if !self.video.isEmpty {
            "watch via \(self.video.map(\.label).joined(separator: "+")) (\(Set(self.video.compactMap { SearchAudit.videoType($0.endpoint) }).sorted().joined(separator: "+").nonEmpty ?? "unknown type"))"
        } else if let browse = self.browse.first {
            "browse via \(browse.label) (\(SearchAudit.pageType(browse.endpoint["browseEndpoint"]) ?? "unknown type"))"
        } else {
            "no recognized destination"
        }
        return "\(self.title) — \(destination)\(self.subtitle.map { " — \($0)" } ?? "")"
    }
}

private struct Shape {
    static let resultKeys = ["musicResponsiveListItemRenderer", "musicTwoRowItemRenderer", "musicMultiRowListItemRenderer"]

    var itemSections: [JSON] = []
    var cards: [JSON] = []
    var shelves: [JSON] = []
    var shelfContinuations: [JSON] = []
    var results: [String: [JSON]] = [:]
    var messages = 0
    var parsed: [String: Int] = [:]
    var ignored: [String: Int] = [:]
    var droppedCards = 0
    var droppedRows = 0
    var coverage: [String] = []
    let tabbed: Bool
    let directSectionList: Bool
    let continuationEnvelope: Bool
    let musicHeader: Bool
    let chips: [SearchAudit.FilterProbe]

    init(_ json: JSON) {
        let contents = json["contents"]
        let shelfContinuation = json["continuationContents", "musicShelfContinuation"]
        let groups = SearchAudit.actionGroups(json)
        let sectionLists = ([contents["sectionListRenderer"]] + contents["tabbedSearchResultsRenderer", "tabs"].array.map {
            $0["tabRenderer", "content", "sectionListRenderer"]
        }).filter { !$0.object.isEmpty }
        self.tabbed = contents["tabbedSearchResultsRenderer"].exists
        self.directSectionList = contents["sectionListRenderer"].exists
        self.continuationEnvelope = !shelfContinuation.object.isEmpty || !groups.isEmpty
        self.musicHeader = json.first("musicHeaderRenderer") != nil
        self.chips = SearchAudit.filterProbes(json)
        self.shelfContinuations = shelfContinuation.object.isEmpty ? [] : [shelfContinuation]
        let containers = shelfContinuation["contents"].array + groups.flatMap(\.items) + sectionLists.flatMap { $0["contents"].array }
        containers.forEach { self.record($0) }
        if self.continuationEnvelope || !sectionLists.isEmpty {
            let parsed = "supported=\(self.parsed.values.reduce(0, +)) (\(Section.counts(self.parsed)))"
            self.coverage = ["Current Kaset parser reachability: \(parsed), unhandled cards=\(self.droppedCards), unhandled result rows=\(self.droppedRows)"]
                + (self.ignored.isEmpty ? [] : ["Current Kaset ignored sections: \(Section.counts(self.ignored))"])
        } else if case .object = contents {
            self.coverage = ["Current Kaset parser reachability: unsupported response root"]
        }
    }

    var rows: [JSON] {
        self.results["musicResponsiveListItemRenderer"] ?? []
    }

    var twoRow: [JSON] {
        self.results["musicTwoRowItemRenderer"] ?? []
    }

    var multiRow: [JSON] {
        self.results["musicMultiRowListItemRenderer"] ?? []
    }

    static func containsResult(_ container: JSON) -> Bool {
        (["musicCardShelfRenderer", "musicShelfRenderer"] + self.resultKeys).contains { container[$0].exists }
            || container["itemSectionRenderer", "contents"].array.contains(where: self.containsResult)
    }

    func isRecognized(_ context: SearchAudit.Context) -> Bool {
        switch context {
        case .automatic: self.tabbed || (self.directSectionList && self.musicHeader && !self.chips.isEmpty)
        case .firstPage: self.tabbed || self.directSectionList
        case .continuation: self.continuationEnvelope
        }
    }

    private mutating func record(_ container: JSON) {
        if case .object = container["musicCardShelfRenderer"] {
            let card = container["musicCardShelfRenderer"]
            self.cards.append(card)
            self.count(Disposition.of(card), dropped: \.droppedCards)
            card["contents"].array.forEach { self.record($0) }
        } else if case .object = container["musicShelfRenderer"] {
            self.shelves.append(container["musicShelfRenderer"])
            container["musicShelfRenderer", "contents"].array.forEach { self.record($0) }
        } else if case .object = container["itemSectionRenderer"] {
            self.itemSections.append(container["itemSectionRenderer"])
            container["itemSectionRenderer", "contents"].array.forEach { self.record($0) }
        } else if let key = Self.resultKeys.first(where: { !container[$0].object.isEmpty }) {
            self.results[key, default: []].append(container[key])
            self.count(Disposition.of(container[key]), dropped: \.droppedRows)
        } else if !container["continuationItemRenderer"].exists {
            self.messages += container["musicMessageRenderer"].exists || container["messageRenderer"].exists ? 1 : 0
            let nested = (["musicCardShelfRenderer"] + Self.resultKeys).reduce(0) { $0 + container.values($1).count }
            if nested > 0 {
                self.ignored[terminalSafe(container.object.keys.min() ?? "unknown"), default: 0] += 1
                self.droppedRows += nested
            }
        }
    }

    private mutating func count(_ disposition: MusicItemKind?, dropped: WritableKeyPath<Shape, Int>) {
        if let disposition {
            self.parsed["\(disposition)", default: 0] += 1
        } else {
            self[keyPath: dropped] += 1
        }
    }
}

private enum Disposition {
    static func of(_ renderer: JSON) -> MusicItemKind? {
        let label = Self.label(renderer)
        let titleRun = SearchAudit.titleRun(renderer).exists ? SearchAudit.titleRun(renderer) : renderer["title", "runs"][0]
        let endpoints = [
            renderer["navigationEndpoint"], titleRun["navigationEndpoint"], renderer["onTap"],
            SearchAudit.play(renderer["thumbnailOverlay"]), SearchAudit.play(renderer["overlay"]),
        ].map(SearchAudit.innertube).filter(\.exists)
        let linked = endpoints.compactMap { Self.linked($0["browseEndpoint"], label: label) }
        if let destination = linked.first(where: { $0 != .podcastEpisode }) {
            return destination
        }
        if endpoints.contains(where: { Self.opensPlaylist($0, label: label) }) {
            return .playlist
        }
        guard renderer["playlistItemData", "videoId"].nonEmptyString != nil || endpoints.contains(where: { SearchAudit.videoID($0) != nil }) else {
            return nil
        }
        let videoType = endpoints.lazy.compactMap(SearchAudit.videoType).first
        return MusicItemKind(playableLabeled: label, videoType: videoType, linksToEpisode: !linked.isEmpty)
    }

    private static func linked(_ browse: JSON, label: MusicItemKind?) -> MusicItemKind? {
        guard let id = browse["browseId"].string else { return nil }
        let pageType = SearchAudit.pageType(browse)
        let kind = MusicItemKind(browseID: id, pageType: pageType)
        return kind == .artist && pageType == nil && label == .profile ? .profile : kind
    }

    private static func opensPlaylist(_ endpoint: JSON, label: MusicItemKind?) -> Bool {
        let id = endpoint["watchPlaylistEndpoint", "playlistId"].string
            ?? (label == .playlist ? endpoint["watchEndpoint", "playlistId"].string : nil)
        return id.flatMap { MusicItemKind(browseID: $0, pageType: nil) } == .playlist
    }

    private static func label(_ renderer: JSON) -> MusicItemKind? {
        let flex = renderer["flexColumns"].array.dropFirst().map { $0["musicResponsiveListItemFlexColumnRenderer", "text"] }
        let containers = flex.isEmpty ? [renderer["subtitle"], renderer["secondSubtitle"]] : flex
        return containers.flatMap { $0["runs"].array.compactMap { $0["text"].string } }
            .flatMap { $0.components(separatedBy: CharacterSet(charactersIn: "•·")) }
            .lazy.compactMap(MusicItemKind.init(label:)).first
    }
}

private extension String {
    var nonEmpty: String? {
        self.isEmpty ? nil : self
    }
}
