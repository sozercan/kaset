import Foundation

enum LibraryContentParser {
    struct LibraryAlbumsPage {
        let albums: [Album]
        let nextPages: [String]
        let isRecognized: Bool
    }

    enum LibraryAlbumsSource {
        case dedicated
        case landingFallback
        case partial

        var isAuthoritative: Bool {
            self == .dedicated
        }
    }

    enum LibraryArtistsSource {
        case dedicated
        case landingFallback
    }

    struct LibraryContent {
        let playlists: [Playlist]
        let albums: [Album]
        let artists: [Artist]
        let podcastShows: [PodcastShow]
        let uploadedSongsPlaylist: Playlist?
        let albumsSource: LibraryAlbumsSource
        let artistsSource: LibraryArtistsSource
        let accountScope: String?

        init(
            playlists: [Playlist],
            albums: [Album] = [],
            artists: [Artist],
            podcastShows: [PodcastShow],
            uploadedSongsPlaylist: Playlist? = nil,
            albumsSource: LibraryAlbumsSource = .dedicated,
            artistsSource: LibraryArtistsSource = .dedicated,
            accountScope: String? = nil
        ) {
            self.playlists = playlists
            self.albums = albums
            self.artists = artists
            self.podcastShows = podcastShows
            self.uploadedSongsPlaylist = uploadedSongsPlaylist
            self.albumsSource = albumsSource
            self.artistsSource = artistsSource
            self.accountScope = accountScope
        }
    }

    private static let albumTypeLabels: Set = ["album", "single", "ep"]
    private static let continuationContainers = [
        ("gridContinuation", "items"), ("musicShelfContinuation", "contents"), ("appendContinuationItemsAction", "continuationItems"),
    ]

    static func parseLibraryContent(_ json: JSON) -> LibraryContent {
        let items = json.sectionList.flatMap { section in
            let shelves = section["itemSectionRenderer", "contents"].array.map { $0["musicShelfRenderer"] } + [section["musicShelfRenderer"]]
            let shelfItems = shelves.flatMap { $0["contents"].array }.filter { $0["musicResponsiveListItemRenderer"].exists }
            return section["gridRenderer", "items"].array + shelfItems
        }
        let parsed = SearchResponse(items: items.compactMap(Self.item))
        return LibraryContent(playlists: parsed.playlists, albums: parsed.albums, artists: parsed.artists, podcastShows: parsed.podcastShows)
    }

    static func parseLibraryArtists(_ json: JSON) -> [Artist] {
        LibraryContentIdentity.deduplicatedArtists(self.parseLibraryContent(json).artists)
    }

    static func mergedLibraryPlaylists(dedicated: [Playlist], fallback: [Playlist]) -> [Playlist] {
        var seen = Set<String>()
        return (dedicated + fallback).filter { seen.insert(LibraryContentIdentity.playlistKey(for: $0)).inserted }
    }

    static func mergedLibraryAlbums(dedicated: [Album], fallback: [Album]) -> [Album] {
        var seen = Set<String>()
        return (dedicated + fallback).filter { seen.insert($0.id).inserted }
    }

    static func parseLibraryAlbumsPage(_ json: JSON) -> LibraryAlbumsPage {
        let generic = Self.parseLibraryContent(json).albums
        let containers = json.all("gridRenderer").map { ($0, "items") } + json.all("musicShelfRenderer").map { ($0, "contents") }
        guard !containers.isEmpty else {
            return LibraryAlbumsPage(albums: generic, nextPages: [], isRecognized: !generic.isEmpty)
        }
        let allowsEmpty = containers.count == 1 && Self.isTrustedSavedAlbumsResponse(json)
        let pages = containers.compactMap { container, itemsKey -> LibraryAlbumsPage? in
            guard let page = Self.albumPage(container, itemsKey: itemsKey) else { return nil }
            let hasSentinel = container[itemsKey].array.contains { $0["continuationItemRenderer"].exists }
            let advertises = hasSentinel || container["continuations"].exists || !page.nextPages.isEmpty
            return !page.albums.isEmpty || advertises || (!hasSentinel && allowsEmpty) ? page : nil
        }
        var seenPages = Set<String>()
        return LibraryAlbumsPage(
            albums: Self.mergedLibraryAlbums(dedicated: generic, fallback: pages.flatMap(\.albums)),
            nextPages: pages.flatMap(\.nextPages).filter { seenPages.insert($0).inserted },
            isRecognized: !pages.isEmpty && pages.allSatisfy(\.isRecognized)
        )
    }

    static func parseLibraryAlbumsContinuation(_ json: JSON) -> LibraryAlbumsPage {
        let match = Self.continuationContainers.lazy.compactMap { key, itemsKey in json.first(key).map { ($0, itemsKey) } }.first
        return match.flatMap { Self.albumPage($0.0, itemsKey: $0.1) } ?? LibraryAlbumsPage(albums: [], nextPages: [], isRecognized: false)
    }

    static func parseUploadedSongsPlaylist(_ json: JSON) -> Playlist? {
        let detail = PlaylistParser.parsePlaylistWithContinuation(json, playlistId: Playlist.uploadedSongsBrowseID).detail
        guard !detail.tracks.isEmpty || (detail.trackCount ?? 0) > 0 else { return nil }
        return Playlist(
            id: Playlist.uploadedSongsBrowseID,
            title: detail.title == "Unknown Playlist" ? "Uploaded Songs" : detail.title,
            description: nil,
            thumbnailURL: detail.thumbnailURL ?? detail.tracks.first?.thumbnailURL,
            trackCount: max(detail.trackCount ?? 0, detail.tracks.count),
            author: Artist.inline(name: "Uploads", namespace: "library-upload")
        )
    }

    private static func albumPage(_ container: JSON, itemsKey: String) -> LibraryAlbumsPage? {
        guard case let .array(items) = container[itemsKey] else { return nil }
        let content = items.filter { !$0["continuationItemRenderer"].exists }
        let albums = content.compactMap { item -> Album? in
            guard case let .album(album) = Self.item(item) else { return nil }
            return album
        }
        let endpoint = items.last?["continuationItemRenderer", "continuationEndpoint"] ?? .null
        let next = container.nextContinuation
            ?? endpoint["continuationCommand", "token"].string
            ?? endpoint["commandExecutorCommand", "commands"].array.lazy.compactMap { $0["continuationCommand", "token"].string }.first
        let advertises = content.count < items.count || container["continuations"].exists
        let recognized = (content.isEmpty || albums.count == content.count) && (!advertises || next != nil)
        return LibraryAlbumsPage(albums: albums, nextPages: [next].compactMap(\.self), isRecognized: recognized)
    }

    private static func isTrustedSavedAlbumsResponse(_ json: JSON) -> Bool {
        let groups = json["responseContext", "serviceTrackingParams"].array.map { $0["params"].array }
        let value: (String) -> String? = { key in
            groups.lazy.compactMap { $0.first { $0["key"].string == key } }.first?["value"].string
        }
        return value("logged_in") == "1" && value("browse_id") == "FEmusic_liked_albums"
    }

    private static func item(_ data: JSON) -> SearchResultItem? {
        let twoRow = data["musicTwoRowItemRenderer"]
        let renderer = twoRow.exists ? twoRow : data["musicResponsiveListItemRenderer"]
        let endpoint = renderer.browseEndpoint
        guard let browseId = endpoint["browseId"].string else { return nil }
        let title = (twoRow.exists ? renderer["title"].firstRunText : renderer.flexTitle) ?? "Unknown"
        let runs = twoRow.exists ? renderer["subtitle", "runs"].array : renderer.flexRuns(1)
        let thumbnailURL = renderer.thumbnailURL
        if browseId.hasPrefix("MPSPP") {
            let author = runs.compactMap { $0["text"].string }.joined().nonEmpty
            return .podcastShow(PodcastShow(id: browseId, title: title, author: author, description: nil, thumbnailURL: thumbnailURL, episodeCount: nil))
        }
        if endpoint.pageType == "MUSIC_PAGE_TYPE_ALBUM" || browseId.hasPrefix("MPRE") || browseId.hasPrefix("OLAK") {
            return .album(Self.album(id: browseId, title: title, runs: runs, renderer: renderer))
        }
        if browseId.hasPrefix("VL") || browseId.hasPrefix("PL") || (twoRow.exists && browseId.hasPrefix("RDCLAK")) {
            let author = MusicItemParser.playlistAuthor(runs: runs)
            let canDelete = PlaylistParser.canDelete(renderer)
            return .playlist(Playlist(id: browseId, title: title, description: nil, thumbnailURL: thumbnailURL, trackCount: nil, author: author, canDelete: canDelete))
        }
        guard Artist.isNavigableId(browseId) else { return nil }
        return .artist(Artist(id: browseId, name: title, thumbnailURL: thumbnailURL, profileKind: Artist.profileKind(forPageType: endpoint.pageType)))
    }

    private static func album(id: String, title: String, runs: [JSON], renderer: JSON) -> Album {
        let texts = runs.compactMap(\.trimmedText).filter { !$0.isEmpty && !["•", "&", ","].contains($0) }
        var seen = Set<String>()
        let linked = runs.compactMap { run -> Artist? in
            let endpoint = run.browseEndpoint
            guard let name = run.trimmedText, !["", "•", "&", ","].contains(name),
                  let artistId = endpoint["browseId"].string, Artist.isNavigableId(artistId), seen.insert(artistId).inserted
            else { return nil }
            return Artist(id: artistId, name: name, profileKind: Artist.profileKind(forPageType: endpoint.pageType))
        }
        let year = texts.first(where: ParsingHelpers.isYear)
        let fallback = texts.last { $0 != year && !Self.albumTypeLabels.contains($0.lowercased()) }
        return Album(
            id: id,
            title: title,
            artists: linked.isEmpty ? fallback.map { [Artist.inline(name: $0, namespace: "library-album-artist")] } ?? [] : linked,
            thumbnailURL: renderer.thumbnailURL,
            year: year,
            trackCount: nil,
            libraryTargetId: renderer.albumLibraryTargetId
        )
    }
}
