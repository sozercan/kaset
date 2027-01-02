import Foundation

@MainActor
final class MockUITestYTMusicClient: YTMusicClientProtocol {
    private typealias Fixtures = UITestMusicFixtures

    var activeAccountIdProvider: (() -> String?)?
    private let homeSections = Fixtures.homeSections()
    private let searchResults = UITestSearchFixtures.load() ?? Fixtures.defaultSearchResults()
    private let playlists = Fixtures.playlists()

    private var activeAccountPlaylists: [Playlist] {
        guard let accountId = self.activeAccountIdProvider?(), accountId != "primary", !accountId.isEmpty else {
            return self.playlists
        }
        let author = Artist.inline(name: "Brand Account", namespace: "playlist-author")
        return [Playlist(
            id: "brand-playlist-\(accountId)",
            title: "Brand Playlist \(accountId)",
            description: "Account-specific mock playlist",
            thumbnailURL: nil,
            trackCount: 8,
            author: author
        )]
    }

    func sections(_ feed: MusicFeed, continuation: String?, forceRefresh _: Bool) async throws -> Page<HomeSection> {
        guard continuation == nil else { return Page(items: []) }
        await Self.pause()
        switch feed {
        case .home, .explore:
            return Page(items: self.homeSections)
        case .moodCategory:
            let items = Fixtures.songs("Mood", seed: "category", range: 0 ..< 10, artists: 3).map(HomeSectionItem.song)
            return Page(items: [HomeSection(id: "mood-section", title: "Top Songs", items: items)])
        default:
            return Page(items: Fixtures.defaultHomeSections())
        }
    }

    func podcastSections(continuation: String?) async throws -> Page<PodcastSection> {
        guard continuation == nil else { return Page(items: []) }
        await Self.pause()
        if UITestConfig.environmentValue(for: UITestConfig.mockPodcastsRegionUnavailableKey) == "true" {
            throw YTMusicError.apiError(message: "HTTP 404", code: 404)
        }
        return Page(items: [])
    }

    func getPodcastShow(browseId _: String) async throws -> PodcastShowDetail {
        await Self.pause()
        let show = PodcastShow(id: "test", title: "Test Show", author: nil, description: nil, thumbnailURL: nil, episodeCount: nil)
        return PodcastShowDetail(show: show, episodes: [], continuationToken: nil, isSubscribed: false)
    }

    func getPodcastEpisodesContinuation(token _: String) async throws -> PodcastEpisodesContinuation {
        await Self.pause()
        return PodcastEpisodesContinuation(episodes: [], continuationToken: nil)
    }

    func search(_: String, filter: SearchFilter) async throws -> SearchResponse {
        await Self.pause()
        return filter == .all ? self.searchResults : SearchResponse(items: self.searchResults.items.filter(filter.matches))
    }

    func getSearchContinuation(token _: String) async throws -> SearchResponse {
        .empty
    }

    func getSearchSuggestions(query: String) async throws -> [SearchSuggestion] {
        await Self.pause(.milliseconds(50))
        return ["songs", "artist", "album"].map { SearchSuggestion(query: "\(query) \($0)") }
    }

    func resetSessionStateForAccountSwitch() {
        APICache.shared.invalidateAll()
    }

    func getLibraryContent() async throws -> PlaylistParser.LibraryContent {
        await Self.pause()
        return PlaylistParser.LibraryContent(
            playlists: self.activeAccountPlaylists,
            albums: Fixtures.libraryAlbums(),
            artists: [],
            podcastShows: []
        )
    }

    func getPlaylist(id: String, forceRefresh _: Bool) async throws -> PlaylistTracksResponse {
        await Self.pause()
        let album = Fixtures.libraryAlbums().first { $0.id == id }
        let playlist = album.map {
            Playlist(
                id: $0.id,
                title: $0.title,
                description: "A mock saved album",
                thumbnailURL: $0.thumbnailURL,
                trackCount: $0.trackCount,
                author: $0.artistsDisplay.isEmpty ? nil : Artist.inline(name: $0.artistsDisplay, namespace: "mock-library-album-artist")
            )
        } ?? (self.activeAccountPlaylists + self.playlists).first { $0.id == id }
            ?? Playlist(
                id: id,
                title: "Test Playlist",
                description: "A test playlist",
                thumbnailURL: nil,
                trackCount: 10,
                author: Artist.inline(name: "Test User", namespace: "playlist-author")
            )
        let targetId = album?.libraryTargetId ?? (id.hasPrefix("OLAK") ? id : nil)
            ?? (id.hasPrefix("MPRE") ? Fixtures.libraryTargetId(forAlbumId: id) : nil)
        let detail = PlaylistDetail(
            playlist: playlist,
            tracks: Fixtures.defaultSongs(count: 10),
            duration: "30 minutes",
            libraryTargetId: targetId
        )
        return PlaylistTracksResponse(detail: detail, continuationToken: nil)
    }

    func getPlaylistContinuation(token _: String, requiresAuth _: Bool, forceRefresh _: Bool) async throws -> PlaylistContinuationResponse {
        PlaylistContinuationResponse(tracks: [], continuationToken: nil)
    }

    func getPlaylistAllTracks(playlistId _: String) async throws -> [Song] {
        await Self.pause()
        return Fixtures.defaultSongs(count: 50)
    }

    func getArtist(id: String) async throws -> ArtistDetail {
        await Self.pause()
        return ArtistDetail(
            artist: Artist(id: id, name: "Test Artist", thumbnailURL: nil),
            description: "A mock artist for UI testing",
            songs: Fixtures.defaultSongs(count: 5),
            orderedSections: [ArtistDetailSection(title: "Albums", content: .albums(Fixtures.defaultAlbums(count: 3)))],
            thumbnailURL: nil
        )
    }

    func getArtistSongs(browseId _: String, params _: String?) async throws -> [Song] {
        await Self.pause()
        return Fixtures.defaultSongs(count: 20)
    }

    func getArtistDiscography(browseId _: String, params _: String?) async throws -> [Album] {
        await Self.pause()
        return Fixtures.defaultAlbums(count: 20)
    }

    func getArtistEpisodesList(browseId _: String, params _: String?) async throws -> [ArtistEpisode] {
        await Self.pause()
        return []
    }

    func rateSong(videoId _: String, rating _: LikeStatus) async throws {
        await Task.yield()
    }

    func editSongLibraryStatus(feedbackTokens _: [String]) async throws {
        await Task.yield()
    }

    func subscribeToPlaylist(playlistId _: String) async throws {
        await Task.yield()
    }

    func unsubscribeFromPlaylist(playlistId _: String) async throws {
        await Task.yield()
    }

    func deletePlaylist(playlistId _: String) async throws {
        await Task.yield()
    }

    func addSongToPlaylist(videoId _: String, playlistId _: String) async throws {
        await Task.yield()
    }

    func removeSongFromPlaylist(videoId _: String, setVideoId _: String, playlistId _: String) async throws {
        await Task.yield()
    }

    func subscribeToPodcast(showId _: String) async throws {
        await Task.yield()
    }

    func unsubscribeFromPodcast(showId _: String) async throws {
        await Task.yield()
    }

    func subscribeToArtist(channelId _: String) async throws {
        await Task.yield()
    }

    func unsubscribeFromArtist(channelId _: String) async throws {
        await Task.yield()
    }

    func getAddToPlaylistOptions(videoId _: String) async throws -> AddToPlaylistMenu {
        let options = self.playlists.map {
            AddToPlaylistOption(
                playlistId: $0.id,
                title: $0.title,
                subtitle: $0.author?.name,
                thumbnailURL: $0.thumbnailURL,
                isSelected: false,
                privacyStatus: nil
            )
        }
        return AddToPlaylistMenu(title: "Add to playlist", options: options, canCreatePlaylist: false)
    }

    func createPlaylist(title _: String, description _: String?, privacyStatus _: PlaylistPrivacyStatus, videoIds _: [String]) async throws -> String {
        "PLMOCKCREATED"
    }

    func getLyrics(videoId _: String) async throws -> Lyrics {
        await Self.pause()
        return Lyrics(text: "These are mock lyrics for UI testing.\n\nVerse 1 of the song.\nVerse 2 of the song.", source: "Mock Source")
    }

    func getTimedLyrics(videoId _: String) async throws -> LyricResult {
        await Self.pause()
        return .unavailable
    }

    func getSong(videoId: String) async throws -> Song {
        await Self.pause()
        return Song(id: videoId, title: "Mock Song", artists: [Artist(id: "mock-artist", name: "Mock Artist")], videoId: videoId)
    }

    func getRadioQueue(videoId: String) async throws -> [Song] {
        await Self.pause()
        return Fixtures.songs("Radio", seed: videoId, range: 0 ..< 25)
    }

    func getMixQueue(playlistId: String, startVideoId _: String?) async throws -> RadioQueueResult {
        await Self.pause()
        return RadioQueueResult(songs: Fixtures.songs("Mix", seed: playlistId, range: 0 ..< 50), continuationToken: "mock-continuation-token")
    }

    func getMixQueueContinuation(continuationToken _: String) async throws -> RadioQueueResult {
        await Self.pause()
        return RadioQueueResult(songs: Fixtures.songs("Mix", seed: "continuation", range: 50 ..< 75), continuationToken: nil)
    }

    func fetchAccountsList(allowGuestMode _: Bool) async throws -> AccountsListResponse {
        let slow = UITestConfig.environmentValue(for: UITestConfig.mockAccountLoadingDelayKey) == "true"
        await Self.pause(.milliseconds(slow ? 800 : 100))
        return AccountsListResponse(googleEmail: "test@example.com", accounts: Fixtures.accounts())
    }

    private static func pause(_ duration: Duration = .milliseconds(100)) async {
        try? await Task.sleep(for: duration)
    }
}
