import Foundation

@MainActor
protocol WebKitManagerProtocol: AnyObject {
    func getSAPISID() async -> String?

    func waitForInitialCookieRestore() async -> CookieRestoreResult

    func invalidateAuthCookieRestoration() async -> Bool

    func clearAllData() async -> Bool

    func beginLogin(clearingSession: Bool) async -> Bool

    func readyLoginSession() async -> String?

    func commitLogin() async -> String?

    func cancelLogin() async -> Bool

    func switchSessionIdentity(to signinURL: URL, expectedBrandId: String?, confirmation: PrimaryAccountConfirmation?) async throws
}

@MainActor
protocol YTMusicClientProtocol: Sendable {
    func sections(_ feed: MusicFeed, continuation: String?, forceRefresh: Bool) async throws -> Page<HomeSection>
    func podcastSections(continuation: String?) async throws -> Page<PodcastSection>
    func getPodcastShow(browseId: String) async throws -> PodcastShowDetail
    func getPodcastEpisodesContinuation(token: String) async throws -> PodcastEpisodesContinuation
    func search(_ query: String, filter: SearchFilter) async throws -> SearchResponse
    func getSearchContinuation(token: String) async throws -> SearchResponse
    func getSearchSuggestions(query: String) async throws -> [SearchSuggestion]
    func resetSessionStateForAccountSwitch()
    func getLibraryContent() async throws -> PlaylistParser.LibraryContent
    func getPlaylist(id: String, forceRefresh: Bool) async throws -> PlaylistTracksResponse
    func getPlaylistAllTracks(playlistId: String) async throws -> [Song]
    func getPlaylistContinuation(token: String, requiresAuth: Bool, forceRefresh: Bool) async throws -> PlaylistContinuationResponse
    func getArtist(id: String) async throws -> ArtistDetail
    func getArtistSongs(browseId: String, params: String?) async throws -> [Song]
    func getArtistDiscography(browseId: String, params: String?) async throws -> [Album]
    func getArtistEpisodesList(browseId: String, params: String?) async throws -> [ArtistEpisode]
    func rateSong(videoId: String, rating: LikeStatus) async throws
    func editSongLibraryStatus(feedbackTokens: [String]) async throws
    func subscribeToPlaylist(playlistId: String) async throws
    func unsubscribeFromPlaylist(playlistId: String) async throws
    func deletePlaylist(playlistId: String) async throws
    func getAddToPlaylistOptions(videoId: String) async throws -> AddToPlaylistMenu
    func addSongToPlaylist(videoId: String, playlistId: String) async throws
    func removeSongFromPlaylist(videoId: String, setVideoId: String, playlistId: String) async throws
    func createPlaylist(title: String, description: String?, privacyStatus: PlaylistPrivacyStatus, videoIds: [String]) async throws -> String
    func subscribeToPodcast(showId: String) async throws
    func unsubscribeFromPodcast(showId: String) async throws
    func subscribeToArtist(channelId: String) async throws
    func unsubscribeFromArtist(channelId: String) async throws
    func getLyrics(videoId: String) async throws -> Lyrics
    func getTimedLyrics(videoId: String) async throws -> LyricResult
    func getSong(videoId: String) async throws -> Song
    func getRadioQueue(videoId: String) async throws -> [Song]
    func getMixQueue(playlistId: String, startVideoId: String?) async throws -> RadioQueueResult
    func getMixQueueContinuation(continuationToken: String) async throws -> RadioQueueResult
    func fetchAccountsList(allowGuestMode: Bool) async throws -> AccountsListResponse
}

extension YTMusicClientProtocol {
    func sections(_ feed: MusicFeed) async throws -> Page<HomeSection> {
        try await self.sections(feed, continuation: nil, forceRefresh: false)
    }

    func fetchAccountsList() async throws -> AccountsListResponse {
        try await self.fetchAccountsList(allowGuestMode: false)
    }

    func getPlaylist(id: String) async throws -> PlaylistTracksResponse {
        try await self.getPlaylist(id: id, forceRefresh: false)
    }

    func getPlaylistContinuation(token: String, requiresAuth: Bool = false) async throws -> PlaylistContinuationResponse {
        try await self.getPlaylistContinuation(token: token, requiresAuth: requiresAuth, forceRefresh: false)
    }
}

@MainActor
protocol PlayerServiceProtocol: AnyObject, Sendable {
    var isPlaying: Bool { get }

    var shuffleEnabled: Bool { get }

    var queue: [Song] { get }

    var activePlaybackQueueIndex: Int? { get }

    func pause() async

    func resume() async

    func next() async

    func previous() async

    func toggleShuffle()

    func reserveMusicPlaybackIntent() -> MusicPlaybackReservation

    func claimMusicPlaybackIntent(_ reservation: MusicPlaybackReservation) -> MusicPlaybackIntent?

    func acceptsMusicPlaybackReservation(_ reservation: MusicPlaybackReservation) -> Bool

    func acceptsMusicPlaybackIntent(_ intent: MusicPlaybackIntent) -> Bool

    func reserveQueueMutation() -> UUID

    func acceptsQueueMutation(_ token: UUID) -> Bool

    @discardableResult
    func playQueue(
        _ songs: [Song],
        startingAt index: Int,
        deferringSmartShuffleFill: Bool,
        intent: MusicPlaybackIntent
    ) async -> UUID?

    func clearQueue()

    func shuffleQueue()

    func appendToQueue(_ songs: [Song])

    func likeCurrentTrack()

    func dislikeCurrentTrack()
}
