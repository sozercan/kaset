import Foundation

@MainActor
struct LibraryContentLoader {
    typealias Parser = LibraryContentParser

    private enum FetchedAlbums {
        case landingFallback
        case dedicated([Album])
        case partial([Album])
    }

    let transport: YTMusicTransport

    func load() async throws -> Parser.LibraryContent {
        let accountScope = self.transport.cacheScope(authenticated: true)
        async let landingJSON = self.browse(["browseId": "FEmusic_library_landing"])
        async let playlistsJSON = self.optionalBrowse(["browseId": "FEmusic_liked_playlists"])
        async let fetchedAlbums = self.fetchAlbums()
        async let artistsJSON = self.optionalBrowse(["browseId": "FEmusic_library_corpus_artists", "params": "ggMCCAU="])
        async let uploads = self.fetchUploads()

        let landing = try await Parser.parseLibraryContent(landingJSON)
        let (albums, albumsSource) = try await Self.resolveAlbums(fetchedAlbums, fallback: landing.albums)
        let playlists = await Self.resolvePlaylists(playlistsJSON, fallback: landing.playlists)
        let (artists, artistsSource) = await Self.resolveArtists(artistsJSON, fallback: landing.artists)
        return await Parser.LibraryContent(
            playlists: playlists,
            albums: albums,
            artists: artists,
            podcastShows: landing.podcastShows,
            uploadedSongsPlaylist: uploads,
            albumsSource: albumsSource,
            artistsSource: artistsSource,
            accountScope: accountScope
        )
    }

    private func browse(_ body: JSON, requiresAuth: Bool = false) async throws -> JSON {
        try await self.transport.request("browse", body, ttl: APICache.TTL.library, requiresAuth: requiresAuth)
    }

    private func optionalBrowse(_ body: JSON) async -> JSON? {
        try? await self.browse(body)
    }

    private func fetchUploads() async -> Playlist? {
        try? await Parser.parseUploadedSongsPlaylist(self.browse(["browseId": .string(Playlist.uploadedSongsBrowseID)]))
    }

    private static func resolvePlaylists(_ json: JSON?, fallback: [Playlist]) -> [Playlist] {
        guard let json else { return fallback }
        let dedicated = Parser.parseLibraryContent(json).playlists
        return dedicated.isEmpty ? fallback : Parser.mergedLibraryPlaylists(dedicated: dedicated, fallback: fallback)
    }

    private static func resolveArtists(_ json: JSON?, fallback: [Artist]) -> ([Artist], Parser.LibraryArtistsSource) {
        let artists = json.map(Parser.parseLibraryArtists) ?? []
        return artists.isEmpty ? (fallback, .landingFallback) : (artists, .dedicated)
    }

    private func fetchAlbums() async throws -> FetchedAlbums {
        let first: Parser.LibraryAlbumsPage
        do {
            first = try await Parser.parseLibraryAlbumsPage(self.browse(["browseId": "FEmusic_liked_albums"]))
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            return .landingFallback
        }
        if !first.isRecognized, first.albums.isEmpty, first.nextPages.isEmpty {
            return .landingFallback
        }
        let (albums, complete) = try await self.remainingAlbums(after: first)
        return complete ? .dedicated(albums) : .partial(albums)
    }

    private static func resolveAlbums(
        _ fetched: FetchedAlbums,
        fallback: [Album]
    ) -> ([Album], Parser.LibraryAlbumsSource) {
        switch fetched {
        case .landingFallback:
            (fallback, .landingFallback)
        case let .dedicated(albums):
            (albums, .dedicated)
        case let .partial(albums):
            (albums.isEmpty ? fallback : Parser.mergedLibraryAlbums(dedicated: albums, fallback: fallback), .partial)
        }
    }

    private func remainingAlbums(after first: Parser.LibraryAlbumsPage) async throws -> ([Album], Bool) {
        guard !first.nextPages.isEmpty else { return (first.albums, first.isRecognized) }
        var albums = first.albums
        var seenAlbumIDs = Set(albums.lazy.map(\.id))
        var pending = first.nextPages
        var requested = Set<String>()
        var complete = first.isRecognized
        while !pending.isEmpty {
            let cursor = pending.removeFirst()
            guard requested.insert(cursor).inserted else {
                complete = false
                continue
            }
            do {
                let page = try await Parser.parseLibraryAlbumsContinuation(
                    self.browse(["continuation": .string(cursor)], requiresAuth: true)
                )
                complete = complete && page.isRecognized
                for album in page.albums where seenAlbumIDs.insert(album.id).inserted {
                    albums.append(album)
                }
                pending += page.nextPages
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                complete = false
            }
        }
        return (albums, complete)
    }
}
