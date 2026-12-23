import Foundation

enum UITestMusicFixtures {
    static func defaultHomeSections() -> [HomeSection] {
        [
            HomeSection(
                id: "quick-picks",
                title: "Quick picks",
                items: self.defaultSongs(count: 8).map { .song($0) }
            ),
            HomeSection(
                id: "listen-again",
                title: "Listen again",
                items: self.defaultSongs(count: 6).map { .song($0) }
            ),
            HomeSection(
                id: "recommended",
                title: "Recommended",
                items: self.defaultSongs(count: 10).map { .song($0) }
            ),
        ]
    }

    private static let podcastShow = PodcastShow(
        id: "MPSPPMockSearchShow",
        title: "Search Podcast",
        author: "Podcast Host",
        description: "A representative podcast search result",
        thumbnailURL: nil,
        episodeCount: 24
    )

    private static let podcastEpisode = PodcastEpisode(
        id: "mock-search-episode",
        title: "Search Podcast Episode",
        showTitle: "Search Podcast",
        showBrowseId: "MPSPPMockSearchShow",
        description: "A representative podcast episode search result",
        thumbnailURL: nil,
        publishedDate: "Jul 19, 2026",
        duration: "32 min",
        durationSeconds: 1920,
        playbackProgress: 0,
        isPlayed: false
    )

    private static let searchVideo = Song(
        id: "search-video-result",
        title: "Search Video",
        artists: [Artist(id: "UCSearchVideoArtist", name: "Video Artist")],
        thumbnailURL: nil,
        videoId: "search-video-result",
        videoAvailability: .available,
        musicVideoType: .omv
    )

    private static let searchAudiobook = Album(
        id: "MPREbMockAudiobook",
        title: "Search Audiobook",
        artists: [Artist.inline(name: "Audiobook Author", namespace: "mock-search-audiobook")],
        thumbnailURL: nil,
        year: "2026",
        trackCount: 18
    )

    static func defaultSearchResults() -> SearchResponse {
        var items: [SearchResultItem] = []
        let songs = self.defaultSongs(count: 5)
        let albums = self.defaultAlbums(count: 2)
        let playlists = self.defaultPlaylists()

        if let firstSong = songs.first {
            items.append(.song(firstSong))
        }
        items.append(.artist(Artist(id: "artist-1", name: "Search Artist 1", thumbnailURL: nil)))
        if let firstAlbum = albums.first {
            items.append(.album(firstAlbum))
        }
        items.append(contentsOf: songs.dropFirst().map(SearchResultItem.song))
        items.append(.video(Self.searchVideo))
        items.append(contentsOf: albums.dropFirst().map(SearchResultItem.album))
        items.append(.audiobook(Self.searchAudiobook))
        items.append(.artist(Artist(id: "artist-2", name: "Search Artist 2", thumbnailURL: nil)))
        items.append(.profile(Artist(
            id: "UCMockSearchProfile",
            name: "Search Profile",
            thumbnailURL: nil,
            subtitle: "@searchprofile",
            profileKind: .profile
        )))
        items.append(contentsOf: playlists.map(SearchResultItem.playlist))
        items.append(.podcastShow(Self.podcastShow))
        items.append(.podcastEpisode(Self.podcastEpisode))

        return SearchResponse(items: items)
    }

    static func defaultPlaylists() -> [Playlist] {
        (0 ..< 5).map { index in
            Playlist(
                id: "playlist-\(index)",
                title: "My Playlist \(index + 1)",
                description: "A great playlist",
                thumbnailURL: nil,
                trackCount: 10 + index * 5,
                author: Artist.inline(name: "Test User", namespace: "playlist-author")
            )
        }
    }

    static func defaultSongs(count: Int) -> [Song] {
        (0 ..< count).map { index in
            Song(
                id: "song-\(index)",
                title: "Test Song \(index + 1)",
                artists: [Artist(id: "artist-\(index % 3)", name: "Artist \(index % 3 + 1)")],
                album: Album(
                    id: "album-\(index % 5)",
                    title: "Album \(index % 5 + 1)",
                    artists: [],
                    thumbnailURL: nil,
                    year: "2024",
                    trackCount: 12
                ),
                duration: TimeInterval(180 + index * 10),
                thumbnailURL: nil,
                videoId: "video-\(index)"
            )
        }
    }

    static func defaultAlbums(count: Int) -> [Album] {
        (0 ..< count).map { index in
            Album(
                id: "album-\(index)",
                title: "Test Album \(index + 1)",
                artists: [Artist(id: "artist-\(index)", name: "Album Artist \(index + 1)")],
                thumbnailURL: nil,
                year: "2024",
                trackCount: 10 + index
            )
        }
    }

    static func homeSections() -> [HomeSection] {
        let configured = Self.environmentArray(UITestConfig.mockHomeSectionsKey).compactMap { section -> HomeSection? in
            guard let id = section["id"].string, let title = section["title"].string else { return nil }
            let items = section["items"].array.compactMap { item -> HomeSectionItem? in
                guard let id = item["id"].string, let title = item["title"].string, let videoId = item["videoId"].string else { return nil }
                let artist = Artist(id: "mock-artist", name: item["artist"].string ?? "Unknown Artist")
                return .song(Song(id: id, title: title, artists: [artist], videoId: videoId))
            }
            return HomeSection(id: id, title: title, items: items)
        }
        return configured.isEmpty ? Self.defaultHomeSections() : configured
    }

    static func playlists() -> [Playlist] {
        let configured = Self.environmentArray(UITestConfig.mockPlaylistsKey).compactMap { playlist -> Playlist? in
            guard let id = playlist["id"].string, let title = playlist["title"].string else { return nil }
            return Playlist(
                id: id,
                title: title,
                description: nil,
                thumbnailURL: nil,
                trackCount: playlist["trackCount"].int,
                author: playlist["author"].string.map { Artist.inline(name: $0, namespace: "playlist-author") }
            )
        }
        return configured.isEmpty ? Self.defaultPlaylists() : configured
    }

    static func accountsList() -> AccountsListResponse {
        let configured = Self.environmentArray(UITestConfig.mockAccountsKey)
        let selected = configured.first { $0["isSelected"].bool == true }?["id"].string
        let accounts = configured.compactMap { account -> UserAccount? in
            guard let id = account["id"].string, let name = account["name"].string else { return nil }
            return UserAccount(
                id: id,
                name: name,
                handle: account["handle"].string,
                brandId: account["brandId"].string,
                thumbnailURL: account["thumbnailURL"].string.flatMap(URL.init(string:))
            )
        }
        let primary = UserAccount(id: "primary", name: "Test User", handle: "@testuser", brandId: nil, thumbnailURL: nil)
        return AccountsListResponse(
            googleEmail: "test@example.com", accounts: accounts.isEmpty ? [primary] : accounts, selectedAccountID: accounts.isEmpty ? primary.id : selected
        )
    }

    static func libraryAlbums() -> [Album] {
        (1 ... 4).map { ordinal in
            let browseId = "MPREbMockLibraryAlbum\(ordinal)"
            return Album(
                id: browseId,
                title: "Test Album \(ordinal)",
                artists: [Artist(id: "UCMockLibraryAlbumArtist\(ordinal)", name: "Album Artist \(ordinal)")],
                thumbnailURL: nil,
                year: "2024",
                trackCount: 9 + ordinal,
                libraryTargetId: Self.libraryTargetId(forAlbumId: browseId)
            )
        }
    }

    static func libraryTargetId(forAlbumId albumId: String) -> String {
        "OLAK5uy_l\(albumId.dropFirst(4))"
    }

    static func songs(_ kind: String, seed: String, range: Range<Int>, artists: Int = 5) -> [Song] {
        range.map { index in
            Song(
                id: "\(kind.lowercased())-\(seed)-\(index)",
                title: "\(kind) Song \(index + 1)",
                artists: [Artist(id: "\(kind.lowercased())-artist-\(index % artists)", name: "\(kind) Artist \(index % artists + 1)")],
                duration: TimeInterval(180 + index * 5),
                videoId: "\(kind.lowercased())-video-\(seed)-\(index)"
            )
        }
    }

    private static func environmentArray(_ key: String) -> [JSON] {
        let text = UITestConfig.environmentValue(for: key) ?? ""
        return (try? JSON(data: Data(text.utf8)))?.array ?? []
    }
}
