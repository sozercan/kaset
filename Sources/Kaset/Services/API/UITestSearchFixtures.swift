import Foundation

enum UITestSearchFixtures {
    private static let groups = ["songs", "videos", "albums", "audiobooks", "artists", "profiles", "playlists", "podcastShows", "podcastEpisodes"]

    private static let aliases: [String: String] = [
        "song": "songs", "songs": "songs", "video": "videos", "videos": "videos", "album": "albums", "albums": "albums",
        "audiobook": "audiobooks", "audiobooks": "audiobooks", "artist": "artists", "artists": "artists",
        "profile": "profiles", "profiles": "profiles", "playlist": "playlists", "playlists": "playlists",
        "podcast": "podcastShows", "podcastshow": "podcastShows", "podcastshows": "podcastShows", "show": "podcastShows",
        "episode": "podcastEpisodes", "podcastepisode": "podcastEpisodes", "podcastepisodes": "podcastEpisodes",
    ]

    static func load() -> SearchResponse? {
        guard let text = UITestConfig.environmentValue(for: UITestConfig.mockSearchResultsKey),
              let json = try? JSON(data: Data(text.utf8)),
              case .object = json
        else {
            return nil
        }
        let items: [SearchResultItem] = if case let .array(explicit) = json["items"] {
            explicit.compactMap { item in
                let type = item["type"].string?.lowercased().filter { $0.isLetter || $0.isNumber }
                return type.flatMap { Self.aliases[$0] }.flatMap { Self.item(item, group: $0) }
            }
        } else {
            Self.groups.flatMap { group in json[group].array.compactMap { Self.item($0, group: group) } }
        }
        return SearchResponse(items: items, continuationToken: json["continuationToken"].string)
    }

    private static func item(_ json: JSON, group: String) -> SearchResultItem? {
        switch group {
        case "songs": self.song(json).map(SearchResultItem.song)
        case "videos": self.song(json, defaultType: .omv).map(SearchResultItem.video)
        case "albums": self.album(json).map(SearchResultItem.album)
        case "audiobooks": self.album(json, kind: .audiobook).map(SearchResultItem.album)
        case "artists": self.artist(json, kind: .artist).map(SearchResultItem.artist)
        case "profiles": self.artist(json, kind: .profile).map(SearchResultItem.profile)
        case "playlists": self.playlist(json).map(SearchResultItem.playlist)
        case "podcastShows": self.show(json).map(SearchResultItem.podcastShow)
        default: self.episode(json).map(SearchResultItem.podcastEpisode)
        }
    }

    private static func url(_ json: JSON) -> URL? {
        json.string.flatMap(URL.init(string:))
    }

    private static func artistNames(_ json: JSON) -> [String] {
        let names = json["artists"].array.compactMap { $0.string ?? $0["name"].string }
        return names.isEmpty ? json["artist"].string.map { [$0] } ?? [] : names
    }

    private static func song(_ json: JSON, defaultType: MusicVideoType? = nil) -> Song? {
        guard let id = json["id"].string, let title = json["title"].string, let videoId = json["videoId"].string else { return nil }
        let names = Self.artistNames(json)
        let artists = names.enumerated().map { Artist(id: "mock-search-artist-\($0.offset)", name: $0.element) }
        let albumArtist = Artist.inline(name: names.first ?? "Unknown", namespace: "mock-search-album")
        let album = json["album"].object.isEmpty
            ? json["albumId"].string.flatMap { albumId in
                json["albumTitle"].string.map {
                    Album(id: AlbumID(albumId), title: $0, artists: [albumArtist], thumbnailURL: nil, year: nil, trackCount: nil)
                }
            }
            : Self.album(json["album"])
        return Song(
            id: id,
            title: title,
            artists: artists.isEmpty ? [Artist(id: "mock", name: "Unknown")] : artists,
            album: album,
            duration: json["duration"].double,
            thumbnailURL: Self.url(json["thumbnailURL"]),
            videoId: videoId,
            isPlayable: json["isPlayable"].bool ?? true,
            videoAvailability: (json["hasVideo"].bool ?? defaultType.map { _ in true }).map(VideoAvailability.init) ?? .unresolved,
            musicVideoType: json["musicVideoType"].string.flatMap(MusicVideoType.init(rawValue:)) ?? defaultType,
            isExplicit: json["isExplicit"].bool ?? false
        )
    }

    private static func album(_ json: JSON, kind: Album.Kind? = nil) -> Album? {
        guard let id = json["id"].string, let title = json["title"].string else { return nil }
        let artists = Self.artistNames(json).map { Artist.inline(name: $0, namespace: "mock-search-album") }
        return Album(
            id: AlbumID(id),
            title: title,
            artists: artists,
            thumbnailURL: Self.url(json["thumbnailURL"]),
            year: json["year"].string,
            trackCount: json["trackCount"].int,
            kind: kind ?? json["kind"].string.flatMap(Album.Kind.init(rawValue:))
        )
    }

    private static func artist(_ json: JSON, kind: ArtistProfileKind) -> Artist? {
        guard let id = json["id"].string, let name = json["name"].string ?? json["title"].string else { return nil }
        return Artist(id: id, name: name, thumbnailURL: Self.url(json["thumbnailURL"]), subtitle: json["subtitle"].string, profileKind: kind)
    }

    private static func playlist(_ json: JSON) -> Playlist? {
        guard let id = json["id"].string, let title = json["title"].string else { return nil }
        return Playlist(
            id: PlaylistID(id),
            title: title,
            description: json["description"].string,
            thumbnailURL: Self.url(json["thumbnailURL"]),
            trackCount: json["trackCount"].int,
            author: json["author"].string.map { Artist.inline(name: $0, namespace: "mock-search-playlist-author") },
            canDelete: json["canDelete"].bool ?? false
        )
    }

    private static func show(_ json: JSON) -> PodcastShow? {
        guard let id = json["id"].string, let title = json["title"].string else { return nil }
        return PodcastShow(
            id: id,
            title: title,
            author: json["author"].string,
            description: json["description"].string,
            thumbnailURL: Self.url(json["thumbnailURL"]),
            episodeCount: json["episodeCount"].int
        )
    }

    private static func episode(_ json: JSON) -> PodcastEpisode? {
        guard let id = json["id"].string, let title = json["title"].string else { return nil }
        return PodcastEpisode(
            id: id,
            title: title,
            showTitle: json["showTitle"].string,
            showBrowseId: json["showBrowseId"].string,
            description: json["description"].string,
            thumbnailURL: Self.url(json["thumbnailURL"]),
            publishedDate: json["publishedDate"].string,
            duration: json["duration"].string,
            durationSeconds: json["durationSeconds"].int,
            playbackProgress: json["playbackProgress"].double ?? 0,
            isPlayed: json["isPlayed"].bool ?? false
        )
    }
}
