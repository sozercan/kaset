import Foundation
import Testing
@testable import Kaset

@MainActor
final class FakeMusicWebPlayer: MusicWebPlaying {
    enum Call: Equatable {
        case load(MusicWebLoad)
        case play
        case pause
        case seek(TimeInterval)
        case volume(Double)
        case inject(videoId: String, after: String)
        case tearDown
        case rebuild(cookieFree: Bool)
        case airPlayPicker
    }

    private(set) var calls: [Call] = []

    var loads: [MusicWebLoad] {
        self.calls.compactMap {
            guard case let .load(load) = $0 else { return nil }
            return load
        }
    }

    func reset() {
        self.calls.removeAll()
    }

    func load(_ load: MusicWebLoad) {
        self.calls.append(.load(load))
    }

    func play() {
        self.calls.append(.play)
    }

    func pause() {
        self.calls.append(.pause)
    }

    func seek(to time: TimeInterval) {
        self.calls.append(.seek(time))
    }

    func setVolume(_ volume: Double) {
        self.calls.append(.volume(volume))
    }

    func injectNext(videoId: String, after sourceVideoId: String) {
        self.calls.append(.inject(videoId: videoId, after: sourceVideoId))
    }

    func tearDown() {
        self.calls.append(.tearDown)
    }

    func rebuild(for dataStore: PlaybackDataStore) {
        self.calls.append(.rebuild(cookieFree: dataStore == .cookieFree))
    }

    func showAirPlayPicker(at _: CGPoint?) {
        self.calls.append(.airPlayPicker)
    }
}

@MainActor
struct PlayerHarness {
    let player = PlayerService()
    let web = FakeMusicWebPlayer()
    let client = MockYTMusicClient()
    let defaults: UserDefaults
    private let suiteName = "PlayerHarness.\(UUID().uuidString)"

    init() {
        self.defaults = UserDefaults(suiteName: self.suiteName) ?? .standard
        self.player.webPlayer = self.web
        self.player.queuePersistenceDefaults = self.defaults
        self.player.setSongLikeStatusManager(SongLikeStatusManager())
        self.player.setYTMusicClient(self.client)
        self.player.shuffleMode = .off
        self.player.repeatMode = .off
        self.player.smartShuffleConfig = { SmartShuffle.Config(isEnabled: false, suggestEveryN: 3, burst: 1, suggestionsAhead: 1) }
        self.player.webSync.handoffTimeout = .milliseconds(20)
        self.player.webSync.injectionRetryDelay = .milliseconds(10)
    }

    func know(_ ids: String..., status: LikeStatus? = .indifferent) {
        let state = SongLibraryState(tokens: FeedbackTokens(add: "mock-add", remove: "mock-remove"))
        for id in ids {
            self.player.songLikeStatusManager.setLibrary(state, for: id)
            self.client.playback.songLibraryStates[id] = state
            if let status {
                self.player.songLikeStatusManager.setStatus(status, for: id)
                self.client.playback.songLikeStatuses[id] = status
            }
        }
    }

    static func songs(_ ids: String...) -> [Song] {
        ids.map { TestFixtures.makeSong(id: $0, duration: 200) }
    }

    enum ProfileConfirmation: CaseIterable {
        case browser, brand, primaryFallback
    }

    func confirmProfile(_ profile: ProfileConfirmation, accounts: AccountService, webKit: MockWebKitManager) async {
        let brand = MockUserAccountData.brandAccountWithSigninURL
        let saved = UserDefaults.standard.string(forKey: "selectedBrandId")
        defer { UserDefaults.standard.set(saved, forKey: "selectedBrandId") }
        let account: UserAccount
        switch profile {
        case .browser: account = MockUserAccountData.primaryAccount
        case .brand: account = brand
        case .primaryFallback:
            account = UserAccount.from(name: "Primary", handle: nil, brandId: nil, thumbnailURL: nil, signinURL: URL(string: "https://example.com/primary"))
            UserDefaults.standard.set(brand.id, forKey: "selectedBrandId")
            webKit.switchErrors = [SessionSwitchError.timedOut]
        }
        self.client.accountsListResponse = AccountsListResponse(googleEmail: "first@example.test", accounts: profile == .primaryFallback ? [account, brand] : [account], selectedAccountID: profile == .browser ? account.id : nil)
        await accounts.fetchAccounts()
        await accounts.waitForSessionPin()
        #expect(accounts.currentAccount == account)
        #expect(accounts.verifiedAccountId == (profile == .browser ? nil : account.id))
    }

    func verifiedPlayback(
        webKit: MockWebKitManager = MockWebKitManager(),
        video: YouTubePlayerService = YouTubePlayerService(playbackController: MockYouTubeWatchPlaybackController())
    ) async throws -> (AuthService, AccountService) {
        webKit.sapisidValue = "mock-sapisid"
        let auth = AuthService(webKitManager: webKit)
        await auth.checkLoginStatus()
        let brand = MockUserAccountData.brandAccountWithSigninURL
        self.client.accountsListResponse = AccountsListResponse(googleEmail: "first@example.test", accounts: [brand], selectedAccountID: nil)
        let accounts = AccountService(ytMusicClient: self.client, authService: auth, webKitManager: webKit)
        await accounts.fetchAccounts()
        await accounts.waitForSessionPin()
        try #require(accounts.verifiedAccountId == brand.id)
        AppServices.bindPlayback(auth: auth, accounts: accounts, player: self.player, youtubePlayer: video)
        return (auth, accounts)
    }

    func playMixWithDelayedContinuation() async -> AsyncGate {
        let gate = AsyncGate()
        self.client.mixQueueResult = RadioQueueResult(songs: PlayerHarness.songs("a"), continuationToken: "next")
        self.client.mixQueueContinuationGate = gate
        self.client.mixQueueContinuationResult = RadioQueueResult(songs: PlayerHarness.songs("b"), continuationToken: nil)
        await self.player.playWithMix(playlistId: "RDmix", startVideoId: nil)
        return gate
    }

    var load: MusicWebLoad? {
        self.player.binding.load
    }

    func send(_ payload: [String: JSON]) {
        var body = payload
        if body["token"] == nil, let token = self.load?.token {
            body["token"] = .string(token)
        }
        guard let event = MusicBridgeEvent(.object(body)) else { return }
        self.player.webSync.handle(event)
    }

    func confirm(_ videoId: String? = nil, playing: Bool = true, progress: Double = 0, duration: Double = 200, isAd: Bool = false) {
        self.send([
            "isAd": .bool(isAd),
            "type": "STATE_UPDATE",
            "videoId": .string(videoId ?? self.load?.videoId ?? ""),
            "isPlaying": .bool(playing),
            "progress": .number(progress),
            "duration": .number(duration),
            "hasReadyMedia": .bool(true),
        ])
    }

    func end(_ videoId: String? = nil) {
        self.send(["type": "TRACK_ENDED", "videoId": .string(videoId ?? self.load?.videoId ?? "")])
    }

    func tearDown(removing url: URL) {
        self.player.transport.stop()
        self.tearDown()
        try? FileManager.default.removeItem(at: url)
    }

    func restored() -> PlayerService {
        let player = PlayerService()
        player.webPlayer = FakeMusicWebPlayer()
        player.queuePersistenceDefaults = self.defaults
        player.smartShuffleConfig = self.player.smartShuffleConfig
        player.session.encodeInBackground = { _ in nil }
        return player
    }

    func tearDown() {
        self.player.session.clearSaved()
        self.defaults.removePersistentDomain(forName: self.suiteName)
    }
}

@MainActor
func eventually(timeout: Duration = .seconds(2), _ condition: @MainActor () -> Bool) async -> Bool {
    let deadline = ContinuousClock.now + timeout
    while !condition() {
        guard ContinuousClock.now < deadline else { return false }
        try? await Task.sleep(for: .milliseconds(5))
    }
    return true
}

extension PlayerService {
    func nowPlay(_ song: Song?) {
        self.beginPlay(of: song.map { song in
            self.queueEntries.first { $0.song.videoId == song.videoId }.map { .queued($0.id) } ?? .standalone(song)
        })
    }
}
