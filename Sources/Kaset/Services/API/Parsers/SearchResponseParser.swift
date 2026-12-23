import Foundation
import MusicCatalog

enum SearchResponseParser {
    private typealias Parsed = (items: [SearchResultItem], tokens: [String])

    static func parse(_ json: JSON) -> SearchResponse {
        let contents = json["contents"]
        let direct = contents["sectionListRenderer"]
        let lists = direct.exists ? [direct] : contents["tabbedSearchResultsRenderer", "tabs"].array.map {
            $0["tabRenderer", "content", "sectionListRenderer"]
        }
        return Self.response(lists.filter(\.exists).map { list in
            Self.merge([Self.containers(list["contents"].array), ([], Self.continuationTokens(list))])
        })
    }

    static func parseContinuation(_ json: JSON) -> SearchResponse {
        let shelf = json["continuationContents", "musicShelfContinuation"]
        let groups = ["onResponseReceivedCommands", "onResponseReceivedActions", "onResponseReceivedEndpoints"]
            .flatMap { json[$0].array }
            .flatMap { action in
                ["appendContinuationItemsAction", "reloadContinuationItemsCommand"].map { action[$0, "continuationItems"].array }
            }
        return Self.response((shelf.exists ? [Self.shelf(shelf)] : []) + groups.map(Self.containers))
    }

    private static func response(_ parts: [Parsed]) -> SearchResponse {
        let parsed = Self.merge(parts)
        var seen = Set<String>()
        let items = parsed.items.filter { seen.insert($0.contentIdentity).inserted }
        return SearchResponse(items: items, continuationToken: parsed.tokens.first)
    }

    private static func merge(_ parts: [Parsed]) -> Parsed {
        (parts.flatMap(\.items), parts.flatMap(\.tokens))
    }

    private static func tokens(_ values: [String?]) -> [String] {
        values.compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }

    private static func continuationTokens(_ renderer: JSON) -> [String] {
        let data = renderer["continuations"].array.flatMap {
            [$0["nextContinuationData", "continuation"].string, $0["reloadContinuationData", "continuation"].string]
        }
        return Self.tokens(data + renderer["contents"].array.map(\.continuationItemToken))
    }

    private static func containers(_ list: [JSON]) -> Parsed {
        self.merge(list.map(self.container))
    }

    private static func shelf(_ shelf: JSON) -> Parsed {
        self.merge([([], self.continuationTokens(shelf)), self.containers(shelf["contents"].array)])
    }

    private static func container(_ container: JSON) -> Parsed {
        let card = container["musicCardShelfRenderer"]
        if card.exists {
            let endpoints = [card.titleRun["navigationEndpoint"], card["navigationEndpoint"], card["onTap"]] + Self.playEndpoints(card)
            let head = Self.item(card, endpoints: endpoints).map { [$0] } ?? []
            return Self.merge([(head, []), Self.containers(card["contents"].array), ([], Self.continuationTokens(card))])
        }
        if container["musicShelfRenderer"].exists {
            return Self.shelf(container["musicShelfRenderer"])
        }
        if container["itemSectionRenderer"].exists {
            return Self.containers(container["itemSectionRenderer", "contents"].array)
        }
        if let item = Self.rendererItem(container) {
            return ([item], [])
        }
        return ([], Self.tokens([container.continuationItemToken]))
    }

    private static func rendererItem(_ container: JSON) -> SearchResultItem? {
        let responsive = container["musicResponsiveListItemRenderer"]
        let twoRow = container["musicTwoRowItemRenderer"]
        let multiRow = container["musicMultiRowListItemRenderer"]
        let responsiveEndpoints = [responsive["navigationEndpoint"], responsive.titleRun["navigationEndpoint"], responsive["onTap"]]
        let twoRowEndpoints = [twoRow["navigationEndpoint"], twoRow.titleRun["navigationEndpoint"], twoRow["onTap"]]
        let multiRowEndpoints = [multiRow["onTap"], multiRow["navigationEndpoint"], multiRow.titleRun["navigationEndpoint"]]
        return (responsive.exists ? Self.item(responsive, endpoints: responsiveEndpoints + [Self.playEndpoint(responsive["overlay"])]) : nil)
            ?? (twoRow.exists ? Self.item(twoRow, endpoints: twoRowEndpoints + Self.playEndpoints(twoRow)) : nil)
            ?? (multiRow.exists ? Self.item(multiRow, endpoints: multiRowEndpoints + [Self.playEndpoint(multiRow["overlay"])]) : nil)
    }

    private static func playEndpoints(_ renderer: JSON) -> [JSON] {
        [self.playEndpoint(renderer["thumbnailOverlay"]), self.playEndpoint(renderer["overlay"])]
    }

    private static func playEndpoint(_ overlay: JSON) -> JSON {
        overlay["musicItemThumbnailOverlayRenderer", "content", "musicPlayButtonRenderer", "playNavigationEndpoint"]
    }

    private static func unwrap(_ endpoint: JSON) -> JSON? {
        guard case .object = endpoint else { return nil }
        if case .object = endpoint["innertubeCommand"] {
            return endpoint["innertubeCommand"]
        }
        return endpoint
    }

    private static func item(_ renderer: JSON, endpoints rawEndpoints: [JSON]) -> SearchResultItem? {
        let endpoints = rawEndpoints.compactMap(Self.unwrap)
        guard let title = renderer.flexTitle ?? renderer["title"].firstRunText else { return nil }
        let kind = Self.contentKind(renderer)
        let targets = endpoints.compactMap { endpoint -> (endpoint: JSON, target: BrowseTarget)? in
            let browse = endpoint["browseEndpoint"]
            return browse.browseTarget.map { (browse, $0) }
        }
        let item = targets.lazy.compactMap {
            Self.browseItem($0.target, label: kind, pageType: $0.endpoint.pageType, title: title, renderer: renderer)
        }.first
        if let item {
            return item
        }
        let watchPlaylist = endpoints.lazy.compactMap {
            $0["watchPlaylistEndpoint", "playlistId"].string ?? (kind == .playlist ? $0["watchEndpoint", "playlistId"].string : nil)
        }.compactMap { BrowseTarget(browseId: $0) }.first { $0.playlist != nil }
        if let watchPlaylist {
            return Self.browseItem(watchPlaylist, label: kind, pageType: nil, title: title, renderer: renderer)
        }
        guard let playable = Self.playable(renderer, endpoints: endpoints) else { return nil }
        switch MusicItemKind(playableLabeled: kind, videoType: playable.type?.rawValue, linksToEpisode: !targets.isEmpty) {
        case .podcastEpisode: return .podcastEpisode(Self.episode(renderer, title: title, videoId: playable.videoId))
        case .video: return .video(Self.song(renderer, title: title, videoId: playable.videoId, type: playable.type))
        default: return .song(Self.song(renderer, title: title, videoId: playable.videoId, type: playable.type))
        }
    }

    private static func playable(_ renderer: JSON, endpoints: [JSON]) -> (videoId: String, type: MusicVideoType?)? {
        let fallbackType = renderer.itemMusicVideoType ?? endpoints.lazy.compactMap { $0["watchEndpoint"].watchMusicVideoType }.first
        if let videoId = renderer["playlistItemData", "videoId"].string, !videoId.isEmpty {
            return (videoId, fallbackType)
        }
        return endpoints.lazy.compactMap { endpoint -> (String, MusicVideoType?)? in
            let watch = endpoint["watchEndpoint"]
            guard let videoId = watch["videoId"].string, !videoId.isEmpty else { return nil }
            return (videoId, watch.watchMusicVideoType ?? fallbackType)
        }.first
    }

    private static func metadataRuns(_ renderer: JSON) -> [JSON] {
        let flex = renderer["flexColumns"].array.indices.dropFirst().flatMap(renderer.flexRuns)
        return flex.isEmpty ? renderer["subtitle", "runs"].array + renderer["secondSubtitle", "runs"].array : flex
    }

    private static func labels(_ renderer: JSON) -> [String] {
        self.metadataRuns(renderer).compactMap { $0["text"].string }.flatMap(SearchMetadata.components)
    }

    private static func contentKind(_ renderer: JSON) -> MusicItemKind? {
        self.labels(renderer).lazy.compactMap(MusicItemKind.init(label:)).first
    }

    private static func metadataComponents(_ renderer: JSON) -> [String] {
        self.labels(renderer).filter { MusicItemKind(label: $0) == nil }
    }

    private static func creator(_ renderer: JSON) -> String? {
        self.metadataComponents(renderer).first { !SearchMetadata.isNonArtist($0) }
    }

    private static func description(_ renderer: JSON) -> String? {
        renderer["description"].text.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.flatMap { $0.isEmpty ? nil : $0 }
    }

    private static func browseItem(
        _ target: BrowseTarget,
        label: MusicItemKind?,
        pageType: String?,
        title: String,
        renderer: JSON
    ) -> SearchResultItem? {
        let thumbnailURL = renderer.thumbnailURL
        let components = Self.metadataComponents(renderer)
        switch target {
        case let .album(id):
            let artists = Self.artists(renderer, plainTextFallback: false)
            let year = components.first(where: ParsingHelpers.isYear)
            var album = Album(id: id, title: title, artists: artists, thumbnailURL: thumbnailURL, year: year, trackCount: nil)
            album.kind = Album.Kind(pageType: pageType, labels: Self.labels(renderer))
            return .album(album)
        case let .artist(id), let .profile(id):
            let isProfile = target == .profile(id) || (pageType == nil && label == .profile)
            let subtitle = components.isEmpty ? nil : components.joined(separator: " • ")
            let artist = Artist(id: id, name: title, thumbnailURL: thumbnailURL, subtitle: subtitle, profileKind: isProfile ? .profile : .artist)
            return isProfile ? .profile(artist) : .artist(artist)
        case let .playlist(id):
            let author = MusicItemParser.firstLinkedCredit(Self.metadataRuns(renderer))
                ?? Self.creator(renderer).map(Credit.text)
            let subtitle = renderer["flexColumns"].exists ? renderer.flexSubtitle : renderer["subtitle"].nonEmptyText
            let count = subtitle.flatMap(ParsingHelpers.extractSongCount)
            return .playlist(Playlist(id: id, title: title, description: nil, thumbnailURL: thumbnailURL, trackCount: count, author: author))
        case let .podcastShow(id):
            let description = Self.description(renderer)
            return .podcastShow(PodcastShow(
                id: id, title: title, author: Self.creator(renderer), description: description, thumbnailURL: thumbnailURL, episodeCount: nil
            ))
        case .podcastEpisode:
            return nil
        }
    }

    private static func song(_ renderer: JSON, title: String, videoId: String, type: MusicVideoType?) -> Song {
        Song(
            id: videoId,
            title: title,
            artists: self.artists(renderer, plainTextFallback: true),
            album: MusicItemParser.flexAlbum(renderer),
            duration: MusicItemParser.flexDuration(renderer),
            thumbnailURL: renderer.thumbnailURL,
            videoId: videoId,
            isPlayable: renderer.isPlayable,
            videoAvailability: type?.hasVideoContent == true ? .available : .unresolved,
            musicVideoType: type,
            isExplicit: renderer.isExplicit
        )
    }

    private static func artists(_ renderer: JSON, plainTextFallback: Bool) -> [Credit] {
        let flexArtists = renderer["flexColumns"].exists ? MusicItemParser.flexArtists(renderer).filter {
            $0.linkID != nil || MusicItemKind(label: $0.name) == nil
        } : []
        guard flexArtists.isEmpty else { return flexArtists }
        let linked = Self.metadataRuns(renderer).compactMap { run -> Credit? in
            guard let name = run.trimmedText, !name.isEmpty else { return nil }
            return Self.unwrap(run["navigationEndpoint"])?["browseEndpoint"].credit(named: name)
        }
        guard linked.isEmpty, plainTextFallback else { return linked }
        return Self.creator(renderer).map { [.text($0)] } ?? []
    }

    private static func episode(_ renderer: JSON, title: String, videoId: String) -> PodcastEpisode {
        let showEndpoint: (JSON) -> String? = { Self.unwrap($0["navigationEndpoint"])?["browseEndpoint", "browseId"].string }
        let showRun = Self.metadataRuns(renderer).first { showEndpoint($0)?.hasPrefix("MPSPP") == true }
        let components = Self.metadataComponents(renderer)
        let published = components.first(where: SearchMetadata.looksLikePublishedDate)
        let durationText = components.first { $0 != published && SearchMetadata.durationSeconds($0) != nil }
        let fallbackShow = components.first { $0 != durationText && $0 != published && !ParsingHelpers.hasLocalizedCountUnit($0) }
        let progress = SearchMetadata.playbackProgress(renderer["playbackProgress"])
        let seconds = MusicItemParser.flexDuration(renderer) ?? durationText.flatMap(SearchMetadata.durationSeconds)
        return PodcastEpisode(
            id: videoId,
            title: title,
            showTitle: showRun?.trimmedText ?? fallbackShow,
            showBrowseId: showRun.flatMap(showEndpoint),
            description: Self.description(renderer),
            thumbnailURL: renderer.thumbnailURL,
            publishedDate: published,
            duration: durationText,
            durationSeconds: seconds.map(Int.init),
            playbackProgress: progress,
            isPlayed: renderer["isPlayed"].bool ?? (progress >= 1)
        )
    }
}
