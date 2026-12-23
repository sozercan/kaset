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

    func switchSessionIdentity(to signinURL: URL, expectedBrandId: String?) async throws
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
    func getCollection(_ id: TrackCollectionID) async throws -> TrackCollectionResponse
    func getPlaylistAllTracks(playlistId: PlaylistID) async throws -> [Song]
    func getPlaylistContinuation(token: String, requiresAuth: Bool) async throws -> PlaylistContinuationResponse
    func getArtist(_ artist: Artist) async throws -> ArtistDetail
    func getArtistSongs(browseId: String, params: String?) async throws -> [Song]
    func getArtistDiscography(browseId: String, params: String?) async throws -> [Album]
    func getArtistEpisodesList(browseId: String, params: String?) async throws -> [ArtistEpisode]
    func rateSong(videoId: String, rating: LikeStatus) async throws
    func editSongLibraryStatus(feedbackTokens: [String]) async throws
    func subscribeToPlaylist(playlistId: PlaylistID) async throws
    func unsubscribeFromPlaylist(playlistId: PlaylistID) async throws
    func deletePlaylist(playlistId: PlaylistID) async throws
    func getAddToPlaylistOptions(videoId: String) async throws -> AddToPlaylistMenu
    func addSongToPlaylist(videoId: String, playlistId: PlaylistID) async throws
    func removeSongFromPlaylist(videoId: String, setVideoId: String, playlistId: PlaylistID) async throws
    func createPlaylist(title: String, description: String?, privacyStatus: PlaylistPrivacyStatus, videoIds: [String]) async throws -> PlaylistID
    func subscribeToPodcast(showId: String) async throws
    func unsubscribeFromPodcast(showId: String) async throws
    func subscribeToArtist(channelId: ChannelID) async throws
    func unsubscribeFromArtist(channelId: ChannelID) async throws
    func getLyrics(videoId: String) async throws -> Lyrics
    func getTimedLyrics(videoId: String) async throws -> LyricResult
    func getSong(videoId: String) async throws -> SongDetails
    func getRadioQueue(videoId: String) async throws -> [Song]
    func getMixQueue(playlistId: PlaylistID, startVideoId: String?) async throws -> RadioQueueResult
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

    func getPlaylistContinuation(token: String) async throws -> PlaylistContinuationResponse {
        try await self.getPlaylistContinuation(token: token, requiresAuth: false)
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
