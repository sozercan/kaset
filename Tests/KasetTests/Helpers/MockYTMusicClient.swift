import Foundation
@testable import Kaset

@MainActor
@dynamicMemberLookup
final class MockYTMusicClient: YTMusicClientProtocol {
    typealias CreatePlaylistCall = MockPlaylistAPI.CreatePlaylistCall
    typealias AddSongToPlaylistCall = MockPlaylistAPI.AddSongToPlaylistCall
    typealias RemoveSongFromPlaylistCall = MockPlaylistAPI.RemoveSongFromPlaylistCall

    let failure = MockFailure()
    let catalog: MockCatalogAPI
    let playback: MockPlaybackAPI
    let library: MockLibraryAPI
    let playlists: MockPlaylistAPI
    let rating: MockRatingAPI

    var shouldThrowError: (any Error)? {
        get { self.failure.error }
        set { self.failure.error = newValue }
    }

    init() {
        self.catalog = MockCatalogAPI(failure: self.failure)
        self.playback = MockPlaybackAPI(failure: self.failure)
        self.library = MockLibraryAPI(failure: self.failure, catalog: self.catalog)
        self.playlists = MockPlaylistAPI(failure: self.failure, playback: self.playback, library: self.library)
        self.rating = MockRatingAPI(failure: self.failure)
    }

    subscript<T>(dynamicMember keyPath: ReferenceWritableKeyPath<MockCatalogAPI, T>) -> T {
        get { self.catalog[keyPath: keyPath] }
        set { self.catalog[keyPath: keyPath] = newValue }
    }

    subscript<T>(dynamicMember keyPath: ReferenceWritableKeyPath<MockPlaybackAPI, T>) -> T {
        get { self.playback[keyPath: keyPath] }
        set { self.playback[keyPath: keyPath] = newValue }
    }

    subscript<T>(dynamicMember keyPath: ReferenceWritableKeyPath<MockLibraryAPI, T>) -> T {
        get { self.library[keyPath: keyPath] }
        set { self.library[keyPath: keyPath] = newValue }
    }

    subscript<T>(dynamicMember keyPath: ReferenceWritableKeyPath<MockPlaylistAPI, T>) -> T {
        get { self.playlists[keyPath: keyPath] }
        set { self.playlists[keyPath: keyPath] = newValue }
    }

    subscript<T>(dynamicMember keyPath: ReferenceWritableKeyPath<MockRatingAPI, T>) -> T {
        get { self.rating[keyPath: keyPath] }
        set { self.rating[keyPath: keyPath] = newValue }
    }

    subscript<T>(dynamicMember keyPath: KeyPath<MockCatalogAPI, T>) -> T {
        self.catalog[keyPath: keyPath]
    }

    subscript<T>(dynamicMember keyPath: KeyPath<MockPlaybackAPI, T>) -> T {
        self.playback[keyPath: keyPath]
    }

    subscript<T>(dynamicMember keyPath: KeyPath<MockLibraryAPI, T>) -> T {
        self.library[keyPath: keyPath]
    }

    subscript<T>(dynamicMember keyPath: KeyPath<MockPlaylistAPI, T>) -> T {
        self.playlists[keyPath: keyPath]
    }

    subscript<T>(dynamicMember keyPath: KeyPath<MockRatingAPI, T>) -> T {
        self.rating[keyPath: keyPath]
    }

    func reset() {
        self.catalog.reset()
        self.playback.reset()
        self.library.reset()
        self.playlists.reset()
        self.rating.reset()
        self.failure.error = nil
    }

    func resumeNextLibraryContentResponse() {
        self.library.resumeNextLibraryContentResponse()
    }

    func resumeNextRemoveSongFromPlaylistResponse() {
        self.playlists.resumeNextRemoveSongFromPlaylistResponse()
    }

    func sections(_ feed: MusicFeed, continuation: String?, forceRefresh: Bool) async throws -> Page<HomeSection> {
        try await self.catalog.sections(feed, continuation: continuation, forceRefresh: forceRefresh)
    }

    func podcastSections(continuation: String?) async throws -> Page<PodcastSection> {
        try await self.catalog.podcastSections(continuation: continuation)
    }

    func getPodcastShow(browseId: String) async throws -> PodcastShowDetail {
        try self.failure.check()
        return PodcastShowDetail(show: TestFixtures.makePodcastShow(id: browseId), episodes: [], continuationToken: nil, isSubscribed: false)
    }

    func getPodcastEpisodesContinuation(token _: String) async throws -> PodcastEpisodesContinuation {
        try self.failure.check()
        return PodcastEpisodesContinuation(episodes: [], continuationToken: nil)
    }

    func search(_ query: String, filter: SearchFilter) async throws -> SearchResponse {
        try await self.catalog.search(query, filter: filter)
    }

    func getSearchContinuation(token: String) async throws -> SearchResponse {
        try await self.catalog.getSearchContinuation(token: token)
    }

    func getSearchSuggestions(query: String) async throws -> [SearchSuggestion] {
        try self.catalog.getSearchSuggestions(query: query)
    }

    func resetSessionStateForAccountSwitch() {
        self.catalog.resetSessionStateForAccountSwitchCallCount += 1
    }

    func getLibraryContent() async throws -> PlaylistParser.LibraryContent {
        try await self.library.getLibraryContent()
    }

    func getCollection(_ id: TrackCollectionID) async throws -> TrackCollectionResponse {
        try await self.playlists.getCollection(id)
    }

    func getPlaylistAllTracks(playlistId: PlaylistID) async throws -> [Song] {
        try self.playlists.getPlaylistAllTracks(playlistId: playlistId)
    }

    func getPlaylistContinuation(token: String, requiresAuth: Bool) async throws -> PlaylistContinuationResponse {
        try await self.playlists.getPlaylistContinuation(token: token, requiresAuth: requiresAuth)
    }

    func getArtist(_ artist: Artist) async throws -> ArtistDetail {
        try self.catalog.getArtist(id: artist.id)
    }

    func getArtistSongs(browseId: String, params _: String?) async throws -> [Song] {
        try self.catalog.getArtistSongs(browseId: browseId)
    }

    func getArtistDiscography(browseId _: String, params _: String?) async throws -> [Album] {
        try self.failure.check()
        return []
    }

    func getArtistEpisodesList(browseId _: String, params _: String?) async throws -> [ArtistEpisode] {
        try self.failure.check()
        return []
    }

    func rateSong(videoId: String, rating: LikeStatus) async throws {
        try await self.rating.rateSong(videoId: videoId, rating: rating)
    }

    func editSongLibraryStatus(feedbackTokens: [String]) async throws {
        try await self.rating.editSongLibraryStatus(feedbackTokens: feedbackTokens)
    }

    func subscribeToPlaylist(playlistId: PlaylistID) async throws {
        try await self.library.subscribeToPlaylist(playlistId: playlistId)
    }

    func unsubscribeFromPlaylist(playlistId: PlaylistID) async throws {
        try await self.library.unsubscribeFromPlaylist(playlistId: playlistId)
    }

    func deletePlaylist(playlistId: PlaylistID) async throws {
        try await self.playlists.deletePlaylist(playlistId: playlistId)
    }

    func getAddToPlaylistOptions(videoId _: String) async throws -> AddToPlaylistMenu {
        try self.failure.check()
        return AddToPlaylistMenu(title: nil, options: [], canCreatePlaylist: false)
    }

    func addSongToPlaylist(videoId: String, playlistId: PlaylistID) async throws {
        try self.playlists.addSongToPlaylist(videoId: videoId, playlistId: playlistId)
    }

    func removeSongFromPlaylist(videoId: String, setVideoId: String, playlistId: PlaylistID) async throws {
        try await self.playlists.removeSongFromPlaylist(videoId: videoId, setVideoId: setVideoId, playlistId: playlistId)
    }

    func createPlaylist(title: String, description: String?, privacyStatus: PlaylistPrivacyStatus, videoIds: [String]) async throws -> PlaylistID {
        try await self.playlists.createPlaylist(CreatePlaylistCall(title: title, description: description, privacyStatus: privacyStatus, videoIds: videoIds))
    }

    func subscribeToPodcast(showId: String) async throws {
        try await self.library.setPodcast(showId, subscribed: true)
    }

    func unsubscribeFromPodcast(showId: String) async throws {
        try await self.library.setPodcast(showId, subscribed: false)
    }

    func subscribeToArtist(channelId: ChannelID) async throws {
        try await self.library.setArtist(channelId, subscribed: true)
    }

    func unsubscribeFromArtist(channelId: ChannelID) async throws {
        try await self.library.setArtist(channelId, subscribed: false)
    }

    func getLyrics(videoId: String) async throws -> Lyrics {
        try self.playback.getLyrics(videoId: videoId)
    }

    func getTimedLyrics(videoId _: String) async throws -> LyricResult {
        try self.failure.check()
        return .unavailable
    }

    func getSong(videoId: String) async throws -> SongDetails {
        try await self.playback.getSong(videoId: videoId)
    }

    func getRadioQueue(videoId: String) async throws -> [Song] {
        try await self.playback.getRadioQueue(videoId: videoId)
    }

    func getMixQueue(playlistId: PlaylistID, startVideoId: String?) async throws -> RadioQueueResult {
        try await self.playback.getMixQueue(playlistId: playlistId, startVideoId: startVideoId)
    }

    func getMixQueueContinuation(continuationToken: String) async throws -> RadioQueueResult {
        try await self.playback.getMixQueueContinuation(continuationToken: continuationToken)
    }

    func fetchAccountsList(allowGuestMode _: Bool) async throws -> AccountsListResponse {
        try await self.playback.fetchAccountsList()
    }
}
