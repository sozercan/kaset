import Foundation

enum AppIntentsError: Error, Equatable, CustomLocalizedStringResourceConvertible {
    case notReady
    case nothingPlaying
    case signInRequired
    case musicDisabled
    case noResults(query: String)
    case playbackFailed(title: String)
    case ratingFailed(title: String)

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .notReady: "Kaset is still starting up. Try again in a moment."
        case .nothingPlaying: "Nothing is playing in Kaset."
        case .signInRequired: "Sign in to YouTube Music in Kaset first."
        case .musicDisabled: "YouTube Music is disabled in Kaset's App Mode settings."
        case let .noResults(query): "No songs found for “\(query)”."
        case let .playbackFailed(title): "Couldn't play “\(title)”."
        case let .ratingFailed(title): "Couldn't rate “\(title)”."
        }
    }
}

struct AppIntentsLibrary: Equatable {
    static let empty = AppIntentsLibrary(playlists: [], albums: [])

    let playlists: [Playlist]
    let albums: [Album]

    var playablePlaylists: [Playlist] {
        self.playlists.filter { !$0.isUploadedSongs }
    }

    var playableAlbums: [Album] {
        self.albums.filter(\.hasNavigableId)
    }
}

@MainActor
final class AppIntentsBridge {
    struct Environment {
        var isAuthInitializing: () -> Bool = { true }
        var hasPersonalAccount: () -> Bool = { false }
        var isMusicEnabled: () -> Bool = { true }
        var transport: (RemoteMusicCommandPayload) -> Bool = { _ in false }
        var libraryDidChange: ((AppIntentsLibrary) -> Void)?
    }

    static let shared = AppIntentsBridge()

    var startupTimeout: Duration = .seconds(30)
    private(set) var playerService: PlayerService?
    private(set) var client: (any YTMusicClientProtocol)?
    private var environment = Environment()
    private var publishedLibrary: AppIntentsLibrary?
    private var isStartupComplete = false
    private var showMainWindowHandler: (() -> Void)?

    var library: AppIntentsLibrary {
        self.publishedLibrary ?? .empty
    }

    func configure(playerService: PlayerService, client: any YTMusicClientProtocol, environment: Environment) {
        self.playerService = playerService
        self.client = client
        self.environment = environment
    }

    func configureForLaunch(playerService: PlayerService, client: any YTMusicClientProtocol, authService: AuthService) {
        let spotlightIndexer = UITestConfig.isUITestMode || UITestConfig.isRunningUnitTests ? nil : SpotlightLibraryIndexer()
        self.configure(playerService: playerService, client: client, environment: Environment(
            isAuthInitializing: { authService.phase == .initializing },
            hasPersonalAccount: { authService.hasPersonalAccount },
            isMusicEnabled: { SettingsManager.shared.appExperience.includesMusic },
            transport: { NowPlayingManager.shared.handleAppIntentCommand($0) },
            libraryDidChange: { library in
                spotlightIndexer?.update(library)
                KasetShortcuts.updateAppShortcutParameters()
            }
        ))
    }

    func setShowMainWindowHandler(_ handler: @escaping () -> Void) {
        self.showMainWindowHandler = handler
    }

    func markStartupComplete() {
        self.isStartupComplete = true
    }

    var isReady: Bool {
        self.playerService != nil && self.isStartupComplete && !self.environment.isAuthInitializing()
    }

    var isSignedIn: Bool {
        self.environment.hasPersonalAccount()
    }

    func waitUntilReady() async -> Bool {
        let deadline = ContinuousClock.now.advanced(by: self.startupTimeout)
        while !self.isReady {
            guard ContinuousClock.now < deadline, !Task.isCancelled else { return false }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return true
    }

    func updateLibrary(_ library: AppIntentsLibrary) {
        guard library != self.publishedLibrary else { return }
        self.publishedLibrary = library
        self.environment.libraryDidChange?(library)
    }

    func sendTransportCommand(_ payload: RemoteMusicCommandPayload) throws {
        guard self.isReady, self.environment.transport(payload) else { throw AppIntentsError.nothingPlaying }
    }

    var currentSong: Song? {
        self.isReady ? self.playerService?.currentTrack : nil
    }

    @discardableResult
    func rateCurrentSong(_ status: LikeStatus) async throws -> Song {
        guard self.isReady, let playerService, let track = playerService.currentTrack else { throw AppIntentsError.nothingPlaying }
        guard playerService.library.canPerformAccountMutation else { throw self.isSignedIn ? AppIntentsError.notReady : .signInRequired }
        let isPending = playerService.songLikeStatusManager.hasPendingRating(for: track.videoId)
        guard playerService.currentTrackLikeStatus != status || isPending else { return track }
        guard let rating = playerService.library.rateCurrentTrack(status), await rating.value == status else {
            throw AppIntentsError.ratingFailed(title: track.title)
        }
        return track
    }

    private func preparePlayback(requiresSignIn: Bool = false) async throws -> (PlayerService, any YTMusicClientProtocol) {
        try self.requireMusic()
        guard await self.waitUntilReady(), let playerService, let client else { throw AppIntentsError.notReady }
        try self.requireMusic()
        guard !requiresSignIn || self.isSignedIn else { throw AppIntentsError.signInRequired }
        self.showMainWindowHandler?()
        return (playerService, client)
    }

    private func requireMusic() throws {
        guard self.environment.isMusicEnabled() else { throw AppIntentsError.musicDisabled }
    }

    func play(song: Song) async throws {
        guard song.isPlayable else { throw AppIntentsError.playbackFailed(title: song.title) }
        let (playerService, _) = try await self.preparePlayback()
        await playerService.playWithRadio(song: song, intent: playerService.beginMusicPlaybackIntent())
    }

    @discardableResult
    func playSearchResult(for query: String) async throws -> Song {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw AppIntentsError.noResults(query: query) }
        let (playerService, client) = try await self.preparePlayback()
        let reservation = playerService.reserveMusicPlaybackIntent()
        guard let song = try await Self.bestSong(in: client.search(trimmed, filter: .songs).songs) else { throw AppIntentsError.noResults(query: trimmed) }
        try self.requireMusic()
        guard let intent = playerService.claimMusicPlaybackIntent(reservation) else { throw AppIntentsError.playbackFailed(title: song.title) }
        await playerService.playWithRadio(song: song, intent: intent)
        return song
    }

    func play(playlist: Playlist) async throws {
        let (playerService, client) = try await self.preparePlayback(requiresSignIn: LikedMusicPlaylist.matches(id: playlist.id))
        let started = await withCheckedContinuation { continuation in
            PlaylistPlaybackActions.playPlaylist(playlist, client: client, playerService: playerService) { continuation.resume(returning: $0) }
        }
        guard started else { throw AppIntentsError.playbackFailed(title: playlist.title) }
    }

    func play(album: Album) async throws {
        let (playerService, client) = try await self.preparePlayback()
        let started = await withCheckedContinuation { continuation in
            AlbumPlaybackActions.playAlbum(album, client: client, playerService: playerService) { continuation.resume(returning: $0) }
        }
        guard started else { throw AppIntentsError.playbackFailed(title: album.title) }
    }

    static func bestSong(in songs: [Song]) -> Song? {
        songs.first { $0.isPlayable && !$0.videoId.isEmpty }
    }

    var knownPlaylists: [Playlist] {
        let library = self.library.playablePlaylists.filter { !LikedMusicPlaylist.matches(id: $0.id) }
        return self.isSignedIn ? [LikedMusicPlaylist.playlist] + library : library
    }

    func searchSongs(matching query: String) async throws -> [Song] {
        try await self.search(query) { try await $0.search($1, filter: .songs).songs.filter(\.isPlayable) }
    }

    func playlists(matching query: String) async throws -> [Playlist] {
        let found = try await self.search(query) { try await $0.search($1, filter: .playlists).playlists }
        return Self.merge(self.knownPlaylists.filter { Self.title($0.title, matches: query) }, found, id: \.id)
    }

    func albums(matching query: String) async throws -> [Album] {
        let found = try await self.search(query) { try await $0.search($1, filter: .albums).albums.filter(\.hasNavigableId) }
        let saved = self.library.playableAlbums.filter { Self.title($0.title, matches: query) || Self.title($0.artistsDisplay, matches: query) }
        return Self.merge(saved, found, id: \.id)
    }

    private func search<Item>(_ query: String, _ fetch: (any YTMusicClientProtocol, String) async throws -> [Item]) async throws -> [Item] {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard self.environment.isMusicEnabled(), !query.isEmpty, let client else { return [] }
        let results = try await fetch(client, query)
        return self.environment.isMusicEnabled() ? results : []
    }

    static func title(_ title: String, matches query: String) -> Bool {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return !query.isEmpty && title.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil
    }

    private static func merge<Item>(_ preferred: [Item], _ others: [Item], id: (Item) -> String) -> [Item] {
        var seen = Set(preferred.map(id))
        return preferred + others.filter { seen.insert(id($0)).inserted }
    }

    func song(videoId: String) async -> Song? {
        guard self.environment.isMusicEnabled() else { return nil }
        if let queued = self.playerService?.queue.first(where: { $0.videoId == videoId }) {
            return queued
        }
        let song = try? await self.client?.getSong(videoId: videoId)
        return self.environment.isMusicEnabled() ? song : nil
    }
}
