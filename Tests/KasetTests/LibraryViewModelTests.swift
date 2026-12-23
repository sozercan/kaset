import Foundation
import Testing
@testable import Kaset

@Suite(.tags(.viewModel))
@MainActor
struct LibraryViewModelTests {
    typealias Content = LibraryContentParser.LibraryContent

    let client = MockYTMusicClient()
    let viewModel: LibraryViewModel

    init() {
        self.viewModel = LibraryViewModel(client: self.client, registerForLibraryMutations: false)
    }

    private func respond(
        playlists: [Playlist] = [],
        albums: [Album] = [],
        artists: [Artist] = [],
        albumsSource: LibraryContentParser.LibraryAlbumsSource = .dedicated,
        artistsSource: LibraryContentParser.LibraryArtistsSource = .dedicated,
        scope: String? = nil
    ) {
        self.client.libraryContentResponses.append(Content(
            playlists: playlists,
            albums: albums,
            artists: artists,
            podcastShows: [],
            albumsSource: albumsSource,
            artistsSource: artistsSource,
            accountScope: scope
        ))
    }

    @Test("Load publishes library content and errors only when nothing is loaded")
    func loadAndError() async {
        #expect(self.viewModel.loadingState == .idle)
        self.client.libraryPlaylists = [TestFixtures.makePlaylist(id: "VLPL1")]
        self.client.libraryPodcastShows = [TestFixtures.makePodcastShow(id: "show-1")]
        await self.viewModel.load()
        #expect(self.viewModel.loadingState == .loaded)
        #expect(self.viewModel.isInLibrary(playlistId: "PL1"))
        #expect(self.viewModel.isInLibrary(podcastId: "show-1"))

        self.client.shouldThrowError = URLError(.notConnectedToInternet)
        await self.viewModel.refresh()
        #expect(self.viewModel.loadingState == .loaded)
        #expect(self.viewModel.playlists.map(\.id) == ["VLPL1"])

        let fresh = LibraryViewModel(client: self.client, registerForLibraryMutations: false)
        await fresh.load()
        guard case .error = fresh.loadingState else {
            Issue.record("Expected error state")
            return
        }
    }

    @Test("Optimistic additions and removals hold until the backend confirms them")
    func optimisticChangesHoldUntilConfirmed() async {
        let kept = TestFixtures.makePlaylist(id: "VLPL-kept")
        let removed = TestFixtures.makePlaylist(id: "VLPL-removed")
        let added = TestFixtures.makePlaylist(id: "VLPL-added")
        self.respond(playlists: [kept, removed])
        await self.viewModel.load()

        self.viewModel.addToLibrary(playlist: added)
        self.viewModel.removeFromLibrary(playlistId: "PL-removed")
        #expect(self.viewModel.playlists.map(\.id) == ["VLPL-added", "VLPL-kept"])

        self.respond(playlists: [kept, removed])
        await self.viewModel.refresh()
        #expect(self.viewModel.playlists.map(\.id) == ["VLPL-added", "VLPL-kept"])

        self.respond(playlists: [added, kept])
        await self.viewModel.refresh()
        self.respond(playlists: [kept, removed])
        await self.viewModel.refresh()
        #expect(self.viewModel.playlists.map(\.id) == ["VLPL-added", "VLPL-kept"])

        for _ in 0 ..< 2 {
            self.respond(playlists: [added, kept])
            await self.viewModel.refresh()
        }
        self.respond(playlists: [kept])
        await self.viewModel.refresh()
        #expect(self.viewModel.playlists.map(\.id) == ["VLPL-kept"])
        #expect(!self.viewModel.isInLibrary(playlistId: "VLPL-added"))
    }

    @Test("Artist identity normalizes MPLA browse IDs to channel IDs")
    func artistIdentity() async {
        self.respond(artists: [
            TestFixtures.makeArtist(id: "MPLAUC-dup", name: "Dup"),
            TestFixtures.makeArtist(id: "UC-dup", name: "Dup"),
        ])
        await self.viewModel.load()
        #expect(self.viewModel.artists.count == 1)
        #expect(self.viewModel.isInLibrary(artistId: "MPLAUC-dup"))

        self.viewModel.addToLibrary(artist: TestFixtures.makeArtist(id: "UC-dup", name: "Dup"))
        #expect(self.viewModel.artists.count == 1)
        self.viewModel.removeFromLibrary(artistId: "MPLAUC-dup")
        #expect(!self.viewModel.isInLibrary(artistId: "UC-dup"))
    }

    @Test("Landing fallback keeps the previous albums and artists while partial pages merge")
    func fallbackAndPartialAlbums() async {
        let album = TestFixtures.makeAlbum(id: "MPRE-a", libraryTargetId: "OLAK-a")
        let artist = TestFixtures.makeArtist(id: "UC-a")
        self.respond(albums: [album], artists: [artist])
        await self.viewModel.load()

        self.respond(albumsSource: .landingFallback, artistsSource: .landingFallback)
        await self.viewModel.refresh()
        #expect(self.viewModel.albums.map(\.id) == ["MPRE-a"])
        #expect(self.viewModel.artists.map(\.id) == ["UC-a"])

        let olakOnly = TestFixtures.makeAlbum(id: "OLAK-a", title: nil)
        let second = TestFixtures.makeAlbum(id: "MPRE-b")
        self.respond(albums: [olakOnly, second], albumsSource: .partial)
        await self.viewModel.refresh()
        #expect(self.viewModel.albums.map(\.id) == ["MPRE-a", "MPRE-b"])
        #expect(self.viewModel.albums.first?.title == album.title)

        self.respond(albums: [], albumsSource: .dedicated)
        await self.viewModel.refresh()
        #expect(self.viewModel.albums.isEmpty)
    }

    @Test("Album membership matches either the MPRE or OLAK identity")
    func albumDualIdentity() async {
        self.respond(albums: [TestFixtures.makeAlbum(id: "MPRE-a")])
        await self.viewModel.load()
        self.viewModel.addToLibrary(album: TestFixtures.makeAlbum(id: "MPRE-a", libraryTargetId: "OLAK-a"))
        #expect(self.viewModel.albums.count == 1)
        #expect(self.viewModel.isInLibrary(albumId: "OLAK-a"))

        self.viewModel.removeFromLibrary(albumId: "MPRE-a", targetPlaylistId: "OLAK-a")
        #expect(!self.viewModel.isInLibrary(albumId: "MPRE-a"))
    }

    @Test("Changing account scope clears content and optimistic state")
    func accountScopeChangeClears() async {
        self.viewModel.activateAccountScope("primary", isPrimary: true)
        self.respond(playlists: [TestFixtures.makePlaylist(id: "VLPL1")], scope: "primary")
        await self.viewModel.load()
        self.viewModel.addToLibrary(podcast: TestFixtures.makePodcastShow(id: "show-1"))

        self.viewModel.activateAccountScope("brand")
        #expect(self.viewModel.loadingState == .idle)
        #expect(self.viewModel.playlists.isEmpty)
        #expect(self.viewModel.podcastShows.isEmpty)

        self.respond(playlists: [TestFixtures.makePlaylist(id: "VLPL2")], scope: "brand")
        await self.viewModel.load()
        #expect(self.viewModel.playlists.map(\.id) == ["VLPL2"])
    }

    @Test("A mutation marks the library for reload on its next activation")
    func reloadOnActivation() async {
        await self.viewModel.load()
        let loads = self.client.getLibraryContentCallCount
        await self.viewModel.reloadIfNeededOnActivation()
        #expect(self.client.getLibraryContentCallCount == loads)

        self.viewModel.markNeedsReloadOnActivation()
        await self.viewModel.reloadIfNeededOnActivation()
        #expect(self.client.getLibraryContentCallCount == loads + 1)
        #expect(!self.viewModel.needsReloadOnActivation)
    }
}
