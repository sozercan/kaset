import Foundation
@testable import Kaset

@MainActor
final class MockLibraryAPI {
    let failure: MockFailure
    let catalog: MockCatalogAPI
    var libraryPlaylists: [Playlist] = []
    var libraryArtists: [Artist] = []
    var libraryPodcastShows: [PodcastShow] = []
    var libraryContentResponses: [PlaylistParser.LibraryContent] = []
    var getLibraryContentCallCount = 0
    var shouldAutoUpdateArtistLibraryOnMutation = true
    var beforeSubscribeToPlaylistReturn: (@MainActor (String) async -> Void)?
    var subscribeToPlaylistIds: [String] = []
    var unsubscribeFromPlaylistIds: [String] = []
    var subscribeToArtistIds: [String] = []
    var unsubscribeFromArtistIds: [String] = []
    var subscribeToArtistDelay: Duration?

    var getLibraryContentCalled: Bool {
        self.getLibraryContentCallCount > 0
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
        try self.failure.check()
        if !self.libraryContentResponses.isEmpty {
            return self.libraryContentResponses.removeFirst()
        }
        return PlaylistParser.LibraryContent(
            playlists: self.libraryPlaylists,
            artists: self.libraryArtists,
            podcastShows: self.libraryPodcastShows
        )
    }

    func subscribeToPlaylist(playlistId: String) async throws {
        self.subscribeToPlaylistIds.append(playlistId)
        await self.beforeSubscribeToPlaylistReturn?(playlistId)
        try self.failure.check()
        let key = LibraryContentIdentity.playlistKey(for: playlistId)
        if !self.libraryPlaylists.contains(where: { LibraryContentIdentity.playlistKey(for: $0.id) == key }) {
            self.libraryPlaylists.insert(TestFixtures.makePlaylist(id: playlistId), at: 0)
        }
    }

    func unsubscribeFromPlaylist(playlistId: String) async throws {
        self.unsubscribeFromPlaylistIds.append(playlistId)
        try self.failure.check()
        self.removePlaylist(playlistId)
    }

    func setPodcast(_ showId: String, subscribed: Bool) async throws {
        try Task.checkCancellation()
        try self.failure.check()
        _ = try PodcastShow.likePlaylistId(showId)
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
        await MockFailure.sleep(subscribed ? self.subscribeToArtistDelay : nil)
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

    func removePlaylist(_ playlistId: String) {
        let key = LibraryContentIdentity.playlistKey(for: playlistId)
        self.libraryPlaylists.removeAll { LibraryContentIdentity.playlistKey(for: $0.id) == key }
    }
}
