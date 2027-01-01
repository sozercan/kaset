import Foundation

@MainActor
final class YTMusicClient: YTMusicClientProtocol {
    private static let nextBody: JSON = [
        "enablePersistentPlaylistPanel": true,
        "isAudioOnly": true,
        "tunerSettingValue": "AUTOMIX_SETTING_NORMAL",
    ]

    let transport: YTMusicTransport

    var brandIdProvider: (() -> String?)? {
        get { self.transport.brandIdProvider }
        set { self.transport.brandIdProvider = newValue }
    }

    var accountScopeProvider: (() -> String?)? {
        get { self.transport.accountScopeProvider }
        set { self.transport.accountScopeProvider = newValue }
    }

    private let cache: APICache

    init(
        authService: AuthService,
        webKitManager: WebKitManager = .shared,
        session: URLSession? = nil,
        apiKeyResolver: YTMusicAPIKeyResolver? = nil,
        cache: APICache = .shared
    ) {
        let session = session ?? URLSession(configuration: APISessionConfiguration.make())
        self.cache = cache
        self.transport = YTMusicTransport(
            authService: authService,
            webKitManager: webKitManager,
            session: session,
            apiKeyResolver: apiKeyResolver ?? YTMusicAPIKeyResolver(session: session),
            cache: cache
        )
    }

    nonisolated static func playlistBrowseId(for id: String) -> String {
        let loadsAsIs = id == Playlist.uploadedSongsBrowseID
            || ["VL", "RD", "MPRE", "UC"].contains { id.hasPrefix($0) }
        return loadsAsIs ? id : "VL\(id)"
    }

    func sections(_ feed: MusicFeed, continuation: String?, forceRefresh: Bool) async throws -> Page<HomeSection> {
        let json = if let continuation {
            try await self.browse(["continuation": .string(continuation)], requiresAuth: feed == .history)
        } else {
            try await self.browse(feed.body, ttl: feed == .history ? nil : APICache.TTL.home, bypassCache: forceRefresh)
        }
        return HomeResponseParser.parse(json)
    }

    func podcastSections(continuation: String?) async throws -> Page<PodcastSection> {
        let body: JSON = continuation.map { ["continuation": .string($0)] } ?? ["browseId": "FEmusic_podcasts"]
        return try await PodcastParser.parseDiscovery(self.browse(body))
    }

    func getPodcastShow(browseId: String) async throws -> PodcastShowDetail {
        let json = try await self.browse(["browseId": .string(browseId)], ttl: APICache.TTL.playlist)
        return PodcastParser.parseShowDetail(json, showId: browseId)
    }

    func getPodcastEpisodesContinuation(token: String) async throws -> PodcastEpisodesContinuation {
        try await PodcastParser.parseEpisodesContinuation(
            self.browse(["continuation": .string(token)], ttl: APICache.TTL.playlist)
        )
    }

    func search(_ query: String, filter: SearchFilter) async throws -> SearchResponse {
        let body: JSON = filter.params.map { ["query": .string(query), "params": .string($0)] } ?? ["query": .string(query)]
        return try await SearchResponseParser.parse(self.transport.request("search", body, ttl: APICache.TTL.search))
    }

    func getSearchContinuation(token: String) async throws -> SearchResponse {
        let json = try await self.transport.request("search", ["continuation": .string(token)], ttl: APICache.TTL.search)
        return SearchResponseParser.parseContinuation(json)
    }

    func getSearchSuggestions(query: String) async throws -> [SearchSuggestion] {
        guard !query.isEmpty else { return [] }
        let json = try await self.transport.request("music/get_search_suggestions", ["input": .string(query)])
        return SearchSuggestionsParser.parse(json)
    }

    func resetSessionStateForAccountSwitch() {
        self.cache.invalidateAll()
    }

    func getLibraryContent() async throws -> PlaylistParser.LibraryContent {
        try await LibraryContentLoader(transport: self.transport).load()
    }

    func getPlaylist(id: String, forceRefresh: Bool) async throws -> PlaylistTracksResponse {
        let json = try await self.browse(["browseId": .string(Self.playlistBrowseId(for: id))], ttl: APICache.TTL.playlist, bypassCache: forceRefresh)
        return PlaylistParser.parsePlaylistWithContinuation(json, playlistId: id)
    }

    func getPlaylistAllTracks(playlistId: String) async throws -> [Song] {
        let json = try await self.transport.request("music/get_queue", ["playlistId": .string(Self.unprefixed(playlistId))])
        return SongMetadataParser.queueTracks(json)
    }

    func getPlaylistContinuation(token: String, requiresAuth: Bool, forceRefresh: Bool) async throws -> PlaylistContinuationResponse {
        try await self.transport.request(
            "browse", ["continuation": .string(token)], ttl: APICache.TTL.home, bypassCache: forceRefresh, requiresAuth: requiresAuth, parse: PlaylistParser.parsePlaylistContinuation
        )
    }

    func getArtist(id: String) async throws -> ArtistDetail {
        var detail = try await ArtistParser.parseArtistDetail(
            self.browse(["browseId": .string(id)], ttl: APICache.TTL.artist),
            artistId: id
        )
        let durations = try await self.durations(detail.songs.filter { $0.duration == nil }.map(\.videoId))
        detail.songs = detail.songs.map { song in
            song.duration == nil ? durations[song.videoId].map { MusicItemParser.song(song, duration: $0) } ?? song : song
        }
        return detail
    }

    func getArtistSongs(browseId: String, params: String?) async throws -> [Song] {
        try await ArtistParser.parseArtistSongs(self.artistBrowse(browseId, params: params))
    }

    func getArtistDiscography(browseId: String, params: String?) async throws -> [Album] {
        try await ArtistParser.parseArtistDiscography(self.artistBrowse(browseId, params: params))
    }

    func getArtistEpisodesList(browseId: String, params: String?) async throws -> [ArtistEpisode] {
        try await ArtistParser.parseArtistEpisodesGrid(self.artistBrowse(browseId, params: params))
    }

    func getLyrics(videoId: String) async throws -> Lyrics {
        let next = try await self.next(videoId: videoId)
        guard let browseId = LyricsParser.lyricsBrowseId(next) else { return .unavailable }
        return try await LyricsParser.parse(self.browse(["browseId": .string(browseId)], ttl: APICache.TTL.lyrics))
    }

    func getTimedLyrics(videoId: String) async throws -> LyricResult {
        let next = try await self.next(videoId: videoId)
        if let synced = LyricsParser.timedLyrics(next) {
            return .synced(synced)
        }
        guard let browseId = LyricsParser.lyricsBrowseId(next) else { return .unavailable }
        let lyrics = try await LyricsParser.parse(self.browse(["browseId": .string(browseId)], ttl: APICache.TTL.lyrics))
        return lyrics.isAvailable ? .plain(lyrics) : .unavailable
    }

    func getSong(videoId: String) async throws -> Song {
        try await SongMetadataParser.parse(self.next(videoId: videoId, ttl: APICache.TTL.songMetadata), videoId: videoId)
    }

    func getRadioQueue(videoId: String) async throws -> [Song] {
        try await SongMetadataParser.queue(self.next(videoId: videoId, playlistId: "RDAMVM\(videoId)")).songs
    }

    func getMixQueue(playlistId: String, startVideoId: String?) async throws -> RadioQueueResult {
        try await SongMetadataParser.queue(self.next(videoId: startVideoId, playlistId: playlistId))
    }

    func getMixQueueContinuation(continuationToken: String) async throws -> RadioQueueResult {
        let body: JSON = ["continuation": .string(continuationToken), "enablePersistentPlaylistPanel": true, "isAudioOnly": true]
        return try await SongMetadataParser.queue(self.transport.request("next", body))
    }

    func fetchAccountsList(allowGuestMode: Bool) async throws -> AccountsListResponse {
        let json = try await self.transport.request("account/accounts_list", [:], requiresAuth: true, allowGuest: allowGuestMode)
        return AccountsListParser.parse(json)
    }

    func rateSong(videoId: String, rating: LikeStatus) async throws {
        let endpoint = switch rating {
        case .like: "like/like"
        case .dislike: "like/dislike"
        case .indifferent: "like/removelike"
        }
        try await self.mutate(endpoint, ["target": ["videoId": .string(videoId)]])
    }

    func editSongLibraryStatus(feedbackTokens: [String]) async throws {
        guard !feedbackTokens.isEmpty else { return }
        try await self.mutate("feedback", ["feedbackTokens": .array(feedbackTokens.map(JSON.string))])
    }

    func deletePlaylist(playlistId: String) async throws {
        try await self.mutate("playlist/delete", ["playlistId": .string(Self.unprefixed(playlistId))])
    }

    func getAddToPlaylistOptions(videoId: String) async throws -> AddToPlaylistMenu {
        let body: JSON = ["videoIds": [.string(videoId)]]
        let json = try await self.transport.request("playlist/get_add_to_playlist", body, ttl: APICache.TTL.library)
        return PlaylistMenuParser.parseAddToPlaylistMenu(json)
    }

    func createPlaylist(title: String, description: String?, privacyStatus: PlaylistPrivacyStatus, videoIds: [String]) async throws -> String {
        var body: [String: JSON] = ["title": .string(title), "privacyStatus": .string(privacyStatus.rawValue)]
        if let description, !description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            body["description"] = .string(description)
        }
        if !videoIds.isEmpty {
            body["videoIds"] = .array(videoIds.map(JSON.string))
        }
        let json = try await self.transport.request("playlist/create", .object(body))
        guard let playlistId = PlaylistMenuParser.parseCreatedPlaylistId(json) else {
            throw YTMusicError.parseError(message: "Missing playlist ID in create playlist response")
        }
        self.cache.invalidateMutationCaches()
        return playlistId
    }

    func addSongToPlaylist(videoId: String, playlistId: String) async throws {
        try await self.editPlaylist(playlistId, ["action": "ACTION_ADD_VIDEO", "addedVideoId": .string(videoId)])
    }

    func removeSongFromPlaylist(videoId: String, setVideoId: String, playlistId: String) async throws {
        let action: JSON = ["action": "ACTION_REMOVE_VIDEO", "removedVideoId": .string(videoId), "setVideoId": .string(setVideoId)]
        try await self.editPlaylist(playlistId, action)
    }

    func subscribeToPlaylist(playlistId: String) async throws {
        try await self.like(playlistId: Self.unprefixed(playlistId), "like/like")
    }

    func unsubscribeFromPlaylist(playlistId: String) async throws {
        try await self.like(playlistId: Self.unprefixed(playlistId), "like/removelike")
    }

    func subscribeToPodcast(showId: String) async throws {
        try await self.like(playlistId: PodcastShow.likePlaylistId(showId), "like/like")
    }

    func unsubscribeFromPodcast(showId: String) async throws {
        try await self.like(playlistId: PodcastShow.likePlaylistId(showId), "like/removelike")
    }

    func subscribeToArtist(channelId: String) async throws {
        try await self.subscription("subscription/subscribe", ["channelIds": [.string(channelId)]])
    }

    func unsubscribeFromArtist(channelId: String) async throws {
        try await self.subscription("subscription/unsubscribe", ["channelIds": [.string(channelId)]])
    }

    private static func unprefixed(_ playlistId: String) -> String {
        playlistId.hasPrefix("VL") ? String(playlistId.dropFirst(2)) : playlistId
    }

    private func durations(_ videoIds: [String]) async throws -> [String: TimeInterval] {
        guard !videoIds.isEmpty else { return [:] }
        let queue: JSON
        do {
            let body: JSON = ["videoIds": .array(videoIds.map(JSON.string))]
            queue = try await self.transport.request("music/get_queue", body, ttl: APICache.TTL.artist)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            return [:]
        }
        let pairs = SongMetadataParser.queueTracks(queue).compactMap { song in song.duration.map { (song.videoId, $0) } }
        return Dictionary(pairs) { first, _ in first }
    }

    private func browse(
        _ body: JSON,
        ttl: TimeInterval? = APICache.TTL.home,
        bypassCache: Bool = false,
        requiresAuth: Bool = false
    ) async throws -> JSON {
        try await self.transport.request("browse", body, ttl: ttl, bypassCache: bypassCache, requiresAuth: requiresAuth)
    }

    private func artistBrowse(_ browseId: String, params: String?) async throws -> JSON {
        let body: JSON = params.map { ["browseId": .string(browseId), "params": .string($0)] } ?? ["browseId": .string(browseId)]
        return try await self.browse(body, ttl: APICache.TTL.artist)
    }

    private func next(videoId: String?, playlistId: String? = nil, ttl: TimeInterval? = nil) async throws -> JSON {
        var body = Self.nextBody.object
        body["videoId"] = videoId.map(JSON.string)
        body["playlistId"] = playlistId.map(JSON.string)
        return try await self.transport.request("next", .object(body), ttl: ttl)
    }

    private func mutate(_ endpoint: String, _ body: JSON) async throws {
        _ = try await self.transport.request(endpoint, body)
        self.cache.invalidateMutationCaches()
    }

    private func editPlaylist(_ playlistId: String, _ action: JSON) async throws {
        try await self.mutate("browse/edit_playlist", ["playlistId": .string(Self.unprefixed(playlistId)), "actions": [action]])
    }

    private func like(playlistId: String, _ endpoint: String) async throws {
        try await self.subscription(endpoint, ["target": ["playlistId": .string(playlistId)]])
    }

    private func subscription(_ endpoint: String, _ body: JSON) async throws {
        _ = try await self.transport.request(endpoint, body)
        self.cache.invalidate(matching: "browse:")
    }
}
