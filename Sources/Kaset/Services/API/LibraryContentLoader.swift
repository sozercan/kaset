import Foundation

@MainActor
struct LibraryContentLoader {
    typealias Parser = LibraryContentParser

    let transport: YTMusicTransport

    func load() async throws -> Parser.LibraryContent {
        let accountScope = self.transport.cacheScope(authenticated: true)
        let landing = try await Parser.parseLibraryContent(self.browse(["browseId": "FEmusic_library_landing"]))
        let playlists = await self.playlists(fallback: landing.playlists)
        let (albums, albumsSource) = try await self.albums(fallback: landing.albums)
        let (artists, artistsSource) = await self.artists(fallback: landing.artists)
        let uploads = try? await Parser.parseUploadedSongsPlaylist(self.browse(["browseId": .string(Playlist.uploadedSongsBrowseID)]))
        return Parser.LibraryContent(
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

    private func playlists(fallback: [Playlist]) async -> [Playlist] {
        guard let json = try? await self.browse(["browseId": "FEmusic_liked_playlists"]) else { return fallback }
        let dedicated = Parser.parseLibraryContent(json).playlists
        return dedicated.isEmpty ? fallback : Parser.mergedLibraryPlaylists(dedicated: dedicated, fallback: fallback)
    }

    private func artists(fallback: [Artist]) async -> ([Artist], Parser.LibraryArtistsSource) {
        let body: JSON = ["browseId": "FEmusic_library_corpus_artists", "params": "ggMCCAU="]
        let artists = await (try? self.browse(body)).map(Parser.parseLibraryArtists) ?? []
        return artists.isEmpty ? (fallback, .landingFallback) : (artists, .dedicated)
    }

    private func albums(fallback: [Album]) async throws -> ([Album], Parser.LibraryAlbumsSource) {
        let first: Parser.LibraryAlbumsPage
        do {
            first = try await Parser.parseLibraryAlbumsPage(self.browse(["browseId": "FEmusic_liked_albums"]))
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            return (fallback, .landingFallback)
        }
        if !first.isRecognized, first.albums.isEmpty, first.nextPages.isEmpty {
            return (fallback, .landingFallback)
        }
        let (albums, complete) = try await self.remainingAlbums(after: first)
        if complete {
            return (albums, .dedicated)
        }
        return (albums.isEmpty ? fallback : Parser.mergedLibraryAlbums(dedicated: albums, fallback: fallback), .partial)
    }

    private func remainingAlbums(after first: Parser.LibraryAlbumsPage) async throws -> ([Album], Bool) {
        var albums = first.albums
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
                albums = Parser.mergedLibraryAlbums(dedicated: albums, fallback: page.albums)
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
