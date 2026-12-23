import Foundation
import Testing
@testable import Kaset

@Suite("App Intents bridge", .serialized, .tags(.service))
@MainActor
struct AppIntentsBridgeTests {
    @Test("Not ready before configuration, startup, or while auth initializes")
    func readinessGate() {
        #expect(!AppIntentsBridge().isReady)

        let environment = AppIntentsHarness.Environment()
        let bridge = AppIntentsHarness.makeBridge(environment: environment, startupComplete: false)
        #expect(!bridge.isReady)

        bridge.markStartupComplete()
        #expect(bridge.isReady)

        environment.isAuthInitializing = true
        #expect(!bridge.isReady)
    }

    @Test("Waiting returns once startup completes and gives up after the timeout")
    func waitUntilReady() async {
        #expect(await !AppIntentsHarness.makeBridge(startupComplete: false).waitUntilReady())
        let bridge = AppIntentsHarness.makeBridge(startupComplete: false)
        bridge.startupTimeout = .seconds(10)
        Task { @MainActor in
            await Task.yield()
            bridge.markStartupComplete()
        }
        #expect(await bridge.waitUntilReady())
    }

    @Test("Transport commands go through the media-key handler only after startup and report unroutable commands")
    func transport() throws {
        let environment = AppIntentsHarness.Environment()
        let bridge = AppIntentsHarness.makeBridge(environment: environment, startupComplete: false)
        #expect(throws: AppIntentsError.nothingPlaying) { try bridge.sendTransportCommand(.pause) }
        #expect(environment.transportPayloads.isEmpty)

        bridge.markStartupComplete()
        try bridge.sendTransportCommand(.togglePlayPause)
        try bridge.sendTransportCommand(.trackNavigation(direction: .forward))
        #expect(environment.transportPayloads == [.togglePlayPause, .trackNavigation(direction: .forward)])

        environment.acceptsTransport = false
        #expect(throws: AppIntentsError.nothingPlaying) { try bridge.sendTransportCommand(.play) }
    }

    @Test("Media keys only accept intent commands when there is something to control")
    func transportTargetRequiresMedia() {
        let empty = PlayerService()
        #expect(!NowPlayingManager.hasTransportTarget(player: empty, routesToYouTubeVideo: false))
        #expect(NowPlayingManager.hasTransportTarget(player: empty, routesToYouTubeVideo: true))

        let loaded = PlayerService()
        loaded.currentTrack = TestFixtures.makeSong(id: "loaded")
        #expect(NowPlayingManager.hasTransportTarget(player: loaded, routesToYouTubeVideo: false))

        let restored = PlayerService()
        restored.currentTrack = TestFixtures.makeSong(id: "restored")
        restored.binding = .deferred(resumeAt: 0)
        #expect(NowPlayingManager.hasTransportTarget(player: restored, routesToYouTubeVideo: false))
    }

    @Test("Rating needs a current track and a personal account")
    func ratingGuards() async {
        await #expect(throws: AppIntentsError.nothingPlaying) { try await AppIntentsHarness.makeBridge(playerService: AppIntentsHarness.signedInPlayer()).rateCurrentSong(.like) }
        let guest = PlayerService()
        guest.currentTrack = TestFixtures.makeSong(id: "guest-track")
        await #expect(throws: AppIntentsError.signInRequired) { try await AppIntentsHarness.makeBridge(playerService: guest).rateCurrentSong(.like) }
    }

    @Test("Liking an already-liked song leaves it liked")
    func likeIsIdempotent() async throws {
        let client = MockYTMusicClient()
        let player = AppIntentsHarness.signedInPlayer(client: client)
        player.currentTrack = TestFixtures.makeSong(id: "liked-track")
        player.songLikeStatusManager.setStatus(.like, for: "liked-track")
        let bridge = AppIntentsHarness.makeBridge(playerService: player, client: client)

        let song = try await bridge.rateCurrentSong(.like)

        #expect(song.videoId == "liked-track")
        #expect(player.currentTrackLikeStatus == .like)
        #expect(client.rateSongRatings.isEmpty)
    }

    @Test("Liking an unrated song likes it, and disliking replaces the like")
    func ratingSetsRequestedStatus() async throws {
        let client = MockYTMusicClient()
        let player = AppIntentsHarness.signedInPlayer(client: client)
        player.currentTrack = TestFixtures.makeSong(id: "rated-track")
        player.songLikeStatusManager.setStatus(.indifferent, for: "rated-track")
        let bridge = AppIntentsHarness.makeBridge(playerService: player, client: client)

        try await bridge.rateCurrentSong(.like)
        #expect(player.currentTrackLikeStatus == .like)

        try await bridge.rateCurrentSong(.dislike)
        #expect(player.currentTrackLikeStatus == .dislike)
        #expect(client.appliedRateSongRatings == [.like, .dislike])
    }

    @Test("A rating YouTube Music rejects reports failure and rolls back")
    func rejectedRatingIsReported() async {
        let client = MockYTMusicClient()
        client.rateSongErrors = [URLError(.notConnectedToInternet)]
        let player = AppIntentsHarness.signedInPlayer(client: client)
        player.currentTrack = TestFixtures.makeSong(id: "rejected-track", title: "Rejected")
        player.songLikeStatusManager.setStatus(.indifferent, for: "rejected-track")
        let bridge = AppIntentsHarness.makeBridge(playerService: player, client: client)

        await #expect(throws: AppIntentsError.ratingFailed(title: "Rejected")) {
            try await bridge.rateCurrentSong(.like)
        }
        #expect(player.currentTrackLikeStatus == .indifferent)
    }

    @Test("A repeated rating waits for the pending one instead of trusting the optimistic status")
    func repeatedRatingWaitsForPendingRequest() async {
        let client = MockYTMusicClient()
        client.rateSongDelay = .milliseconds(20)
        client.rateSongErrors = [URLError(.notConnectedToInternet), URLError(.notConnectedToInternet)]
        let player = AppIntentsHarness.signedInPlayer(client: client)
        player.currentTrack = TestFixtures.makeSong(id: "pending-track", title: "Pending")
        player.songLikeStatusManager.setStatus(.indifferent, for: "pending-track")
        let bridge = AppIntentsHarness.makeBridge(playerService: player, client: client)

        player.likeCurrentTrack()
        await #expect(throws: AppIntentsError.ratingFailed(title: "Pending")) {
            try await bridge.rateCurrentSong(.like)
        }
        #expect(client.rateSongRatings == [.like, .like])
        #expect(player.currentTrackLikeStatus == .indifferent)
    }

    @Test("The best song is the first playable result")
    func bestSongSkipsUnplayable() {
        let unplayable = Song(id: "blocked", title: "Blocked", artists: [], videoId: "blocked", isPlayable: false)
        let playable = TestFixtures.makeSong(id: "playable")

        #expect(AppIntentsBridge.bestSong(in: [unplayable, playable])?.videoId == "playable")
        #expect(AppIntentsBridge.bestSong(in: [unplayable]) == nil)
    }

    @Test("Playing a search result shows the window and plays the best match")
    func playSearchResultPlaysBestMatch() async throws {
        AppIntentsHarness.resetSingletonPlayer()
        defer { AppIntentsHarness.resetSingletonPlayer() }
        let client = MockYTMusicClient()
        let match = TestFixtures.makeSong(id: "match", title: "Get Lucky")
        client.songsSearchResponse = SearchResponse(items: [.song(match)])
        let player = PlayerService()
        player.setYTMusicClient(client)
        let environment = AppIntentsHarness.Environment()
        let bridge = AppIntentsHarness.makeBridge(playerService: player, client: client, environment: environment)

        let song = try await bridge.playSearchResult(for: "  get lucky  ")

        #expect(song.videoId == "match")
        #expect(client.searchQueries.last == "get lucky")
        #expect(environment.showMainWindowCount == 1)
        #expect(player.currentTrack?.videoId == "match")
    }

    @Test("Playback started during a search wins over the search result")
    func newerPlaybackSupersedesSearchResult() async {
        AppIntentsHarness.resetSingletonPlayer()
        defer { AppIntentsHarness.resetSingletonPlayer() }
        let client = MockYTMusicClient()
        client.songsSearchResponse = SearchResponse(items: [.song(TestFixtures.makeSong(id: "match", title: "Get Lucky"))])
        let searchStarted = AsyncGate()
        let releaseSearch = AsyncGate()
        client.beforeSearchReturn = { _, _ in
            await searchStarted.open()
            await releaseSearch.wait()
        }
        let player = PlayerService()
        player.setYTMusicClient(client)
        let bridge = AppIntentsHarness.makeBridge(playerService: player, client: client)

        let request = Task { try await bridge.playSearchResult(for: "get lucky") }
        await searchStarted.wait()
        await player.playQueue([TestFixtures.makeSong(id: "chosen")], startingAt: 0)
        await releaseSearch.open()

        await #expect(throws: AppIntentsError.playbackFailed(title: "Get Lucky")) {
            try await request.value
        }
        #expect(player.currentTrack?.videoId == "chosen")
    }

    @Test("Blank queries and searches with nothing playable report no results", arguments: ["nothing", "   "])
    func playSearchResultWithoutMatches(query: String) async {
        let client = MockYTMusicClient()
        client.songsSearchResponse = .empty
        await #expect(throws: AppIntentsError.noResults(query: query)) { try await AppIntentsHarness.makeBridge(client: client).playSearchResult(for: query) }
        #expect(client.searchQueries.count == (query == "nothing" ? 1 : 0))
    }
}
