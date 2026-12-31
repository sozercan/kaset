import Foundation
import Observation

@MainActor
@Observable
final class LibraryViewModel {
    typealias Content = LibraryContentParser.LibraryContent

    private(set) var loadingState: LoadingState = .idle
    private(set) var currentAccountScope: String?
    private(set) var needsReloadOnActivation = false
    private var content: Content?
    private var playlistOverlay = OptimisticOverlay<Playlist> { [LibraryContentIdentity.playlistKey(for: $0.id)] }
    private var albumOverlay = OptimisticOverlay<Album>(identity: LibraryContentIdentity.albumKeys)
    private var artistOverlay = OptimisticOverlay<Artist> { [LibraryContentIdentity.artistKey(for: $0.id)] }
    private var podcastOverlay = OptimisticOverlay<PodcastShow> { [$0.id] }
    @ObservationIgnored private var loadTask: Task<Void, Never>?

    let client: any YTMusicClientProtocol

    init(client: any YTMusicClientProtocol, registerForLibraryMutations: Bool = true) {
        self.client = client
        if registerForLibraryMutations {
            LibraryMutationBroadcaster.shared.register(self)
        }
    }

    var playlists: [Playlist] {
        self.playlistOverlay.apply(to: self.content?.playlists ?? [])
    }

    var albums: [Album] {
        self.albumOverlay.apply(to: self.content?.albums ?? [])
    }

    var artists: [Artist] {
        self.artistOverlay.apply(to: self.content?.artists ?? [])
    }

    var podcastShows: [PodcastShow] {
        self.podcastOverlay.apply(to: self.content?.podcastShows ?? [])
    }

    var uploadedSongsPlaylist: Playlist? {
        self.content?.uploadedSongsPlaylist
    }

    func activateAccountScope(_ accountScope: String?, isPrimary: Bool = false) {
        guard self.currentAccountScope != accountScope else { return }
        let clearsState = self.currentAccountScope != nil
            || (accountScope != nil && !isPrimary && accountScope != "primary")
        self.currentAccountScope = accountScope
        guard clearsState else { return }
        self.loadTask?.cancel()
        self.loadTask = nil
        self.resetContent()
        self.loadingState = .idle
    }

    func isInLibrary(playlistId: String) -> Bool {
        let keys: Set = [LibraryContentIdentity.playlistKey(for: playlistId)]
        switch self.playlistOverlay.membership(of: keys) {
        case .added: return true
        case .removed: return false
        case nil: return (self.content?.playlists ?? []).contains { LibraryContentIdentity.playlistKey(for: $0.id) == keys.first }
        }
    }

    func isInLibrary(albumId: String, targetPlaylistId: String? = nil) -> Bool {
        let keys = Set([albumId, targetPlaylistId].compactMap(\.self))
        return self.albums.contains { !LibraryContentIdentity.albumKeys(for: $0).isDisjoint(with: keys) }
    }

    func isInLibrary(artistId: String) -> Bool {
        let key = LibraryContentIdentity.artistKey(for: artistId)
        return self.artists.contains { LibraryContentIdentity.artistKey(for: $0.id) == key }
    }

    func isInLibrary(podcastId: String) -> Bool {
        self.podcastShows.contains { $0.id == podcastId }
    }

    func addToLibrary(playlist: Playlist) {
        self.playlistOverlay.add(playlist)
    }

    func removeFromLibrary(playlistId: String) {
        self.playlistOverlay.remove([LibraryContentIdentity.playlistKey(for: playlistId)])
    }

    func discardOptimisticPlaylist(playlistId: String) {
        self.playlistOverlay.discard([LibraryContentIdentity.playlistKey(for: playlistId)])
    }

    func addToLibrary(album: Album) {
        self.albumOverlay.add(album)
    }

    func removeFromLibrary(albumId: String, targetPlaylistId: String? = nil) {
        self.albumOverlay.remove(Set([albumId, targetPlaylistId].compactMap(\.self)))
    }

    func addToLibrary(artist: Artist, libraryArtistId: String? = nil) {
        self.artistOverlay.add(LibraryContentIdentity.canonicalArtist(artist, libraryArtistID: libraryArtistId))
    }

    func removeFromLibrary(artistId: String) {
        self.artistOverlay.remove([LibraryContentIdentity.artistKey(for: artistId)])
    }

    func discardOptimisticArtist(artistId: String) {
        self.artistOverlay.discard([LibraryContentIdentity.artistKey(for: artistId)])
    }

    func addToLibrary(podcast: PodcastShow) {
        self.podcastOverlay.add(podcast)
    }

    func removeFromLibrary(podcastId: String) {
        self.podcastOverlay.remove([podcastId])
    }

    func markNeedsReloadOnActivation() {
        self.needsReloadOnActivation = true
    }

    func reloadIfNeededOnActivation() async {
        guard self.needsReloadOnActivation else { return }
        self.needsReloadOnActivation = false
        await self.refresh()
    }

    func load() async {
        if let loadTask {
            await loadTask.value
            return
        }
        await self.startLoad()
    }

    func refresh() async {
        self.loadTask?.cancel()
        await self.startLoad()
    }

    private func startLoad() async {
        self.loadingState = self.content == nil ? .loading : .loadingMore
        let task = Task { await self.fetch() }
        self.loadTask = task
        await task.value
        if self.loadTask == task {
            self.loadTask = nil
        }
    }

    private func fetch() async {
        do {
            let incoming = try await self.client.getLibraryContent()
            try Task.checkCancellation()
            self.apply(incoming)
            self.loadingState = .loaded
        } catch {
            guard !Task.isCancelled else { return }
            DiagnosticsLogger.api.error("Failed to load library: \(error.localizedDescription)")
            self.loadingState = self.content == nil ? .error(LoadingError(from: error)) : .loaded
        }
    }

    private func apply(_ incoming: Content) {
        if let scope = self.content?.accountScope, let incomingScope = incoming.accountScope, scope != incomingScope {
            self.resetContent()
        }
        let previous = self.content
        let artists = LibraryContentIdentity.deduplicatedArtists(incoming.artists)
        let keepsArtists = incoming.artistsSource == .landingFallback && !(previous?.artists.isEmpty ?? true)
        let albums = Self.resolvedAlbums(incoming, previous: previous)
        self.content = Content(
            playlists: LibraryContentIdentity.deduplicatedPlaylists(incoming.playlists),
            albums: albums.albums,
            artists: keepsArtists ? previous?.artists ?? [] : artists,
            podcastShows: incoming.podcastShows,
            uploadedSongsPlaylist: incoming.uploadedSongsPlaylist,
            albumsSource: albums.source,
            artistsSource: incoming.artistsSource,
            accountScope: incoming.accountScope
        )
        self.playlistOverlay.confirm(against: incoming.playlists)
        self.podcastOverlay.confirm(against: incoming.podcastShows)
        if incoming.albumsSource == .dedicated {
            self.albumOverlay.confirm(against: incoming.albums)
        }
        if incoming.artistsSource == .dedicated {
            self.artistOverlay.confirm(against: artists)
        }
    }

    private static func resolvedAlbums(
        _ incoming: Content,
        previous: Content?
    ) -> (albums: [Album], source: LibraryContentParser.LibraryAlbumsSource) {
        let deduplicated = LibraryContentIdentity.deduplicatedAlbums(incoming.albums)
        guard let previous, previous.albumsSource != .landingFallback else {
            return (deduplicated, incoming.albumsSource)
        }
        switch incoming.albumsSource {
        case .dedicated:
            return (deduplicated, .dedicated)
        case .partial:
            return (LibraryContentIdentity.mergingPartialAlbums(existing: previous.albums, incoming: deduplicated), .partial)
        case .landingFallback:
            return (previous.albums, previous.albumsSource)
        }
    }

    private func resetContent() {
        self.content = nil
        self.playlistOverlay.discardAll()
        self.albumOverlay.discardAll()
        self.artistOverlay.discardAll()
        self.podcastOverlay.discardAll()
    }
}
