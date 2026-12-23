import Foundation

enum ArtistParser {
    private struct Carousel {
        let renderer: JSON
        let title: String?
        let items: [ArtistShelfItem]
    }

    static func parseArtistDetail(_ json: JSON, artistId: String) -> ArtistDetail {
        let sections = json.sectionList
        let shelves = sections.map { $0["musicShelfRenderer"] }.filter { $0["contents"].exists }
        let carousels: [Carousel] = sections.map { $0["musicCarouselShelfRenderer"] }.filter { $0["contents"].exists }.map { renderer in
            let title = renderer["header", "musicCarouselShelfBasicHeaderRenderer", "title"].firstRunText
            return Carousel(renderer: renderer, title: title, items: renderer["contents"].array.compactMap { Self.shelfItem($0, shelfTitle: title) })
        }
        let items = carousels.flatMap(\.items)
        let moreEndpoints = carousels.compactMap { carousel in
            carousel.items.first.flatMap { item in Self.moreEndpoint(carousel.renderer).map { (item.kind, $0) } }
        }
        let songsEndpoint = shelves.last { $0["bottomEndpoint", "browseEndpoint", "browseId"].exists }?["bottomEndpoint", "browseEndpoint"]
        let header = Self.header(json, artistId: artistId)
        return ArtistDetail(
            artist: header.artist,
            description: header.description,
            songs: shelves.flatMap { Self.songs($0["contents"].array) },
            songsSectionTitle: shelves.lazy.compactMap { $0["title"].firstRunText }.first,
            orderedSections: carousels.flatMap(Self.sections),
            albums: items.compactMap(\.album),
            singles: items.compactMap(\.single),
            episodes: items.compactMap(\.episode),
            playlistsByArtist: items.compactMap(\.playlist),
            relatedArtists: items.compactMap(\.artist),
            podcasts: items.compactMap(\.podcast),
            moreEndpoints: Dictionary(moreEndpoints) { _, last in last },
            thumbnailURL: header.artist.thumbnailURL,
            channelId: header.channelId,
            isSubscribed: header.isSubscribed,
            subscriberCount: header.subscriberCount,
            subscribedButtonText: header.subscribedButtonText,
            unsubscribedButtonText: header.unsubscribedButtonText,
            monthlyAudience: header.monthlyAudience,
            hasMoreSongs: songsEndpoint != nil || shelves.contains { $0["continuations"].exists },
            songsBrowseId: songsEndpoint?["browseId"].string,
            songsParams: songsEndpoint?["params"].string,
            mixPlaylistId: header.mixPlaylistId,
            mixVideoId: header.mixVideoId
        )
    }

    static func parseArtistSongs(_ json: JSON) -> [Song] {
        let sections = json.sectionList
        let songs = sections.flatMap { Self.songs($0["musicShelfRenderer", "contents"].array) }
        return songs.isEmpty ? sections.flatMap { Self.songs($0["musicPlaylistShelfRenderer", "contents"].array) } : songs
    }

    static func parseArtistEpisodesGrid(_ json: JSON) -> [ArtistEpisode] {
        self.gridItems(json).compactMap { Self.episode($0["musicMultiRowListItemRenderer"]) }
    }

    static func parseArtistDiscography(_ json: JSON) -> [Album] {
        self.gridItems(json).compactMap { item in
            let renderer = item["musicTwoRowItemRenderer"]
            guard let browseId = renderer.browseEndpoint["browseId"].string, browseId.hasPrefix("MPRE") || browseId.hasPrefix("OLAK") else {
                return nil
            }
            let title = renderer["title"].firstRunText ?? "Unknown Album"
            let year = renderer["subtitle", "runs"].array.last?["text"].string
            return Album(id: browseId, title: title, artists: [], thumbnailURL: renderer.thumbnailURL, year: year, trackCount: nil)
        }
    }

    private static func gridItems(_ json: JSON) -> [JSON] {
        json.sectionList.flatMap { $0["gridRenderer", "items"].array }
    }

    private static func songs(_ items: [JSON]) -> [Song] {
        items.compactMap { MusicItemParser.song(responsive: $0["musicResponsiveListItemRenderer"]) }
    }

    private static func sections(_ carousel: Carousel) -> [ArtistDetailSection] {
        let title = carousel.title
        let items = carousel.items
        let sections = [
            ArtistDetailSection(title: title ?? "Albums", content: .albums(items.compactMap(\.album))),
            ArtistDetailSection(title: title ?? "Singles & EPs", content: .albums(items.compactMap(\.single))),
            ArtistDetailSection(title: title ?? "Playlists", content: .playlists(items.compactMap(\.playlist))),
            ArtistDetailSection(title: title ?? "Artists", content: .artists(items.compactMap(\.artist))),
        ]
        return sections.filter {
            switch $0.content {
            case let .albums(albums): !albums.isEmpty
            case let .playlists(playlists): !playlists.isEmpty
            case let .artists(artists): !artists.isEmpty
            }
        }
    }

    private static func moreEndpoint(_ carousel: JSON) -> ShelfMoreEndpoint? {
        let button = carousel["header", "musicCarouselShelfBasicHeaderRenderer", "moreContentButton", "buttonRenderer"]
        let endpoint = (button["command"].object.isEmpty ? button["navigationEndpoint"] : button["command"])["browseEndpoint"]
        guard let browseId = endpoint["browseId"].string, let pageType = endpoint.pageType.flatMap(ShelfMoreEndpoint.PageType.init) else {
            return nil
        }
        return ShelfMoreEndpoint(browseId: browseId, params: endpoint["params"].string, pageType: pageType)
    }

    private static func shelfItem(_ data: JSON, shelfTitle: String?) -> ArtistShelfItem? {
        if let episode = episode(data["musicMultiRowListItemRenderer"]) {
            return .episode(episode)
        }
        let renderer = data["musicTwoRowItemRenderer"]
        guard renderer["navigationEndpoint"].exists else { return nil }
        let endpoint = renderer.browseEndpoint
        if let browseId = endpoint["browseId"].string, browseId.hasPrefix("MPSPP") {
            let title = renderer["title"].firstRunText ?? "Unknown Show"
            let author = renderer["subtitle"].nonEmptyText
            return .podcast(PodcastShow(id: browseId, title: title, author: author, description: nil, thumbnailURL: renderer.thumbnailURL, episodeCount: nil))
        }
        switch Self.carouselItem(renderer) {
        case let .album(album)?:
            let lowercased = shelfTitle?.lowercased() ?? ""
            let isSingles = lowercased.contains("single") || lowercased.contains(" ep") || lowercased.hasPrefix("ep")
            return isSingles ? .single(album) : .album(album)
        case let .playlist(playlist)?:
            return .playlist(playlist)
        case let .artist(artist)?:
            return .artist(artist)
        case .song?, .link?, nil:
            return nil
        }
    }

    private static func carouselItem(_ renderer: JSON) -> HomeSectionItem? {
        let endpoint = renderer.browseEndpoint
        guard let browseId = endpoint["browseId"].string else { return nil }
        let title = renderer["title"].firstRunText ?? "Unknown"
        let runs = renderer["subtitle", "runs"]
        let thumbnailURL = renderer.thumbnailURL
        if browseId.hasPrefix("MPRE") || browseId.hasPrefix("OLAK") {
            let year = runs.array.last?["text"].string
            return .album(Album(id: browseId, title: title, artists: [], thumbnailURL: thumbnailURL, year: year, trackCount: nil))
        }
        if endpoint.pageType == "MUSIC_PAGE_TYPE_PLAYLIST" || ["VL", "PL", "RD"].contains(where: browseId.hasPrefix) {
            let author = runs.exists ? MusicItemParser.playlistAuthor(runs: runs.array) : nil
            return .playlist(Playlist(id: browseId, title: title, description: nil, thumbnailURL: thumbnailURL, trackCount: nil, author: author))
        }
        guard JSON.artistPageTypes.contains(endpoint.pageType ?? "") || Artist.isNavigableId(browseId) else { return nil }
        let subtitle = renderer["subtitle"].text?.trimmingCharacters(in: .whitespacesAndNewlines)
        return .artist(Artist(
            id: browseId,
            name: title,
            thumbnailURL: thumbnailURL,
            subtitle: subtitle?.isEmpty == false ? subtitle : nil,
            profileKind: Artist.profileKind(forPageType: endpoint.pageType)
        ))
    }

    private static func episode(_ renderer: JSON) -> ArtistEpisode? {
        guard let videoId = renderer["onTap", "watchEndpoint", "videoId"].string, !videoId.isEmpty else { return nil }
        return ArtistEpisode(
            videoId: videoId,
            title: renderer["title"].firstRunText ?? "Unknown",
            subtitle: renderer["subtitle"].nonEmptyText,
            description: renderer["description"].nonEmptyText,
            thumbnailURL: renderer.thumbnailURL,
            isLive: renderer["badges"].array.contains { $0["liveBadgeRenderer"].exists }
        )
    }

    private static func header(_ json: JSON, artistId: String) -> ArtistHeader {
        let immersive = json["header", "musicImmersiveHeaderRenderer"]
        let visual = immersive["title"].firstRunText == nil ? json["header", "musicVisualHeaderRenderer"] : .null
        return ArtistHeader(renderers: [visual, immersive].filter(\.exists), json: json, artistId: artistId)
    }
}
