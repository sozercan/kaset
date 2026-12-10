import Foundation
@testable import Kaset

@MainActor
final class MockLibraryAPI {
    let failure: MockFailure
    let catalog: MockCatalogAPI
    var libraryPlaylists: [Playlist] = []
    var libraryAlbums: [Album] = []
    var libraryArtists: [Artist] = []
    var libraryPodcastShows: [PodcastShow] = []
    var uploadedSongsPlaylist: Playlist?
    var libraryContentResponses: [PlaylistParser.LibraryContent] = []
    var libraryContentResponseDelays: [Duration] = []
    var shouldWaitForLibraryContentResponse = false
    var onGetLibraryContent: (@MainActor () -> Void)?
    var getLibraryContentCallCount = 0
    var shouldAutoUpdatePlaylistLibraryOnMutation = true
    var shouldAutoUpdatePodcastLibraryOnMutation = true
    var shouldAutoUpdateArtistLibraryOnMutation = true
    var beforeSubscribeToPlaylistReturn: (@MainActor (String) async -> Void)?
    var beforeSubscribeToPodcastReturn: (@MainActor (String) async -> Void)?
    var beforeUnsubscribeFromPlaylistReturn: (@MainActor (String) async -> Void)?
    var subscribeToPlaylistIds: [String] = []
    var unsubscribeFromPlaylistIds: [String] = []
    var subscribeToArtistIds: [String] = []
    var unsubscribeFromArtistIds: [String] = []
    var subscribeToArtistDelay: Duration?
    var unsubscribeFromArtistDelay: Duration?
    private var libraryContentWaiters: [CheckedContinuation<Void, Never>] = []

    var getLibraryContentCalled: Bool {
        self.getLibraryContentCallCount > 0
    }

    var subscribeToPlaylistCalled: Bool {
        !self.subscribeToPlaylistIds.isEmpty
    }

    var unsubscribeFromPlaylistCalled: Bool {
        !self.unsubscribeFromPlaylistIds.isEmpty
    }

    var subscribeToArtistCalled: Bool {
        !self.subscribeToArtistIds.isEmpty
    }

    var unsubscribeFromArtistCalled: Bool {
        !self.unsubscribeFromArtistIds.isEmpty
    }

    init(failure: MockFailure, catalog: MockCatalogAPI) {
        self.failure = failure
        self.catalog = catalog
    }

    func getLibraryContent() async throws -> PlaylistParser.LibraryContent {
        self.getLibraryContentCallCount += 1
        self.onGetLibraryContent?()
        if self.shouldWaitForLibraryContentResponse {
            await withCheckedContinuation { self.libraryContentWaiters.append($0) }
        }
        if !self.libraryContentResponseDelays.isEmpty {
            await MockFailure.sleep(self.libraryContentResponseDelays.removeFirst())
        }
        try self.failure.check()
        if !self.libraryContentResponses.isEmpty {
            return self.libraryContentResponses.removeFirst()
        }
        return PlaylistParser.LibraryContent(
            playlists: self.libraryPlaylists,
            albums: self.libraryAlbums,
            artists: self.libraryArtists,
            podcastShows: self.libraryPodcastShows,
            uploadedSongsPlaylist: self.uploadedSongsPlaylist
        )
    }

    func resumeNextLibraryContentResponse() {
        guard !self.libraryContentWaiters.isEmpty else { return }
        self.libraryContentWaiters.removeFirst().resume()
    }

    func subscribeToPlaylist(playlistId: String) async throws {
        self.subscribeToPlaylistIds.append(playlistId)
        await self.beforeSubscribeToPlaylistReturn?(playlistId)
        try self.failure.check()
        let key = LibraryContentIdentity.playlistKey(for: playlistId)
        if self.shouldAutoUpdatePlaylistLibraryOnMutation,
           !self.libraryPlaylists.contains(where: { LibraryContentIdentity.playlistKey(for: $0.id) == key })
        {
            self.libraryPlaylists.insert(TestFixtures.makePlaylist(id: playlistId), at: 0)
        }
    }

    func unsubscribeFromPlaylist(playlistId: String) async throws {
        self.unsubscribeFromPlaylistIds.append(playlistId)
        await self.beforeUnsubscribeFromPlaylistReturn?(playlistId)
        try self.failure.check()
        self.removePlaylist(playlistId)
    }

    func setPodcast(_ showId: String, subscribed: Bool) async throws {
        if subscribed {
            await self.beforeSubscribeToPodcastReturn?(showId)
        }
        try Task.checkCancellation()
        try self.failure.check()
        _ = try PodcastShow.likePlaylistId(showId)
        guard self.shouldAutoUpdatePodcastLibraryOnMutation else { return }
        self.libraryPodcastShows.removeAll { $0.id == showId }
        if subscribed {
            self.libraryPodcastShows.insert(TestFixtures.makePodcastShow(id: showId), at: 0)
        }
    }

    func setArtist(_ channelId: String, subscribed: Bool) async throws {
        if subscribed {
            self.subscribeToArtistIds.append(channelId)
        } else {
            self.unsubscribeFromArtistIds.append(channelId)
        }
        await MockFailure.sleep(subscribed ? self.subscribeToArtistDelay : self.unsubscribeFromArtistDelay)
        try Task.checkCancellation()
        try self.failure.check()
        guard self.shouldAutoUpdateArtistLibraryOnMutation else { return }
        let key = LibraryContentIdentity.artistKey(for: channelId)
        let existing = self.libraryArtists.contains { LibraryContentIdentity.artistKey(for: $0.id) == key }
        if !subscribed {
            self.libraryArtists.removeAll { LibraryContentIdentity.artistKey(for: $0.id) == key }
        } else if !existing {
            let artist = self.catalog.artistDetails.values.first { $0.channelId == channelId }?.artist
            self.libraryArtists.insert(artist ?? TestFixtures.makeArtist(id: "MPLA\(channelId)"), at: 0)
        }
    }

    func reset() {
        self.getLibraryContentCallCount = 0
        self.libraryContentResponses = []
        self.libraryContentResponseDelays = []
        self.shouldWaitForLibraryContentResponse = false
        while !self.libraryContentWaiters.isEmpty {
            self.libraryContentWaiters.removeFirst().resume()
        }
        self.onGetLibraryContent = nil
        self.subscribeToPlaylistIds = []
        self.unsubscribeFromPlaylistIds = []
        self.beforeSubscribeToPlaylistReturn = nil
        self.beforeSubscribeToPodcastReturn = nil
        self.beforeUnsubscribeFromPlaylistReturn = nil
        self.subscribeToArtistIds = []
        self.unsubscribeFromArtistIds = []
        self.subscribeToArtistDelay = nil
        self.unsubscribeFromArtistDelay = nil
    }

    func removePlaylist(_ playlistId: String) {
        guard self.shouldAutoUpdatePlaylistLibraryOnMutation else { return }
        let key = LibraryContentIdentity.playlistKey(for: playlistId)
        self.libraryPlaylists.removeAll { LibraryContentIdentity.playlistKey(for: $0.id) == key }
    }
}
