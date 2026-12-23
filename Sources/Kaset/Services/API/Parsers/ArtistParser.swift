import Foundation

enum ArtistParser {
    static func parseArtistDetail(_ json: JSON, artistId: String) -> ArtistDetail {
        let sections = json.sectionList
        let shelves = sections.map { $0["musicShelfRenderer"] }.filter { $0["contents"].exists }
        let header = Self.header(json, artistId: artistId)
        let carousels = sections.map { $0["musicCarouselShelfRenderer"] }.filter { $0["contents"].exists }
        let songsEndpoint = shelves.last { $0["bottomEndpoint", "browseEndpoint", "browseId"].exists }?["bottomEndpoint", "browseEndpoint"]
        return ArtistDetail(
            artist: header.artist,
            description: header.description,
            songs: shelves.flatMap { Self.songs($0["contents"].array) },
            songsSectionTitle: shelves.lazy.compactMap { $0["title"].firstRunText }.first,
            sections: carousels.flatMap { Self.sections($0, artist: header.artist) },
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
            return Self.album(renderer, browseId: browseId)
        }
    }

    private static func gridItems(_ json: JSON) -> [JSON] {
        json.sectionList.flatMap { $0["gridRenderer", "items"].array }
    }

    private static func songs(_ items: [JSON]) -> [Song] {
        items.compactMap { MusicItemParser.song(responsive: $0["musicResponsiveListItemRenderer"]) }
    }

    private static func sections(_ carousel: JSON, artist: Artist) -> [ArtistDetailSection] {
        let title = carousel["header", "musicCarouselShelfBasicHeaderRenderer", "title"].firstRunText
        let items = carousel["contents"].array
        let twoRows = items.map { $0["musicTwoRowItemRenderer"] }.filter { $0["navigationEndpoint"].exists }
        let shows = twoRows.compactMap(Self.podcast)
        let browseItems = twoRows.compactMap(Self.carouselItem)
        let episodes = items.compactMap { Self.episode($0["musicMultiRowListItemRenderer"]) }
        let albums = browseItems.compactMap(\.album)
        let playlists = browseItems.compactMap(\.playlist)
        let artists = browseItems.compactMap(\.artist)
        let sections = [
            episodes.isEmpty ? nil : ArtistDetailSection(title: title ?? "Latest episodes", content: .episodes(episodes)),
            albums.isEmpty ? nil : ArtistDetailSection(title: title ?? "Albums", content: .albums(albums)),
            playlists.isEmpty ? nil : ArtistDetailSection(title: title ?? "Playlists", content: .playlists(playlists)),
            artists.isEmpty ? nil : ArtistDetailSection(title: title ?? "Artists", content: .artists(artists)),
            shows.isEmpty ? nil : ArtistDetailSection(title: title ?? "Podcasts", content: .podcasts(shows)),
        ].compactMap(\.self)
        return sections.map { section in
            var section = section
            section.more = Self.more(carousel, section: section, artist: artist)
            return section
        }
    }

    private static func more(_ carousel: JSON, section: ArtistDetailSection, artist: Artist) -> MusicDestination? {
        let button = carousel["header", "musicCarouselShelfBasicHeaderRenderer", "moreContentButton", "buttonRenderer"]
        let endpoint = (button["command"].object.isEmpty ? button["navigationEndpoint"] : button["command"])["browseEndpoint"]
        guard let browseId = endpoint["browseId"].string else { return nil }
        let seeAll = ArtistSeeAllDestination(title: section.title, endpoint: BrowseEndpoint(browseId: browseId, params: endpoint["params"].string))
        switch (endpoint.pageType, section.content) {
        case ("MUSIC_PAGE_TYPE_ARTIST_DISCOGRAPHY", .albums):
            return .discography(seeAll)
        case ("MUSIC_PAGE_TYPE_ARTIST", .episodes):
            return .artistEpisodes(seeAll)
        case ("MUSIC_PAGE_TYPE_PLAYLIST", _):
            return .playlist(Playlist(id: browseId, title: section.title, description: nil, thumbnailURL: nil, trackCount: nil, author: artist))
        default:
            return nil
        }
    }

    private static func podcast(_ renderer: JSON) -> PodcastShow? {
        guard let browseId = renderer.browseEndpoint["browseId"].string, browseId.hasPrefix("MPSPP") else { return nil }
        return PodcastShow(
            id: browseId,
            title: renderer["title"].firstRunText ?? "Unknown Show",
            author: renderer["subtitle"].nonEmptyText,
            description: nil,
            thumbnailURL: renderer.thumbnailURL,
            episodeCount: nil
        )
    }

    private static func album(_ renderer: JSON, browseId: String) -> Album {
        let labels = renderer["subtitle", "runs"].array.compactMap(\.trimmedText)
        return Album(
            id: browseId,
            title: renderer["title"].firstRunText ?? "Unknown Album",
            artists: [],
            thumbnailURL: renderer.thumbnailURL,
            year: labels.last,
            trackCount: nil,
            kind: Album.Kind(pageType: renderer.browseEndpoint.pageType, labels: labels)
        )
    }

    private static func carouselItem(_ renderer: JSON) -> HomeSectionItem? {
        let endpoint = renderer.browseEndpoint
        guard let browseId = endpoint["browseId"].string, !browseId.hasPrefix("MPSPP") else { return nil }
        let title = renderer["title"].firstRunText ?? "Unknown"
        let runs = renderer["subtitle", "runs"]
        let thumbnailURL = renderer.thumbnailURL
        if browseId.hasPrefix("MPRE") || browseId.hasPrefix("OLAK") {
            return .album(Self.album(renderer, browseId: browseId))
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
