import AVFoundation
import Foundation
import Testing
@testable import Kaset

@Suite(.serialized, .tags(.service))
@MainActor
final class AccountServiceTests {
    struct Services {
        let account: AccountService
        let auth: AuthService
        let client: MockYTMusicClient
        let webKit: MockWebKitManager

        @MainActor func fetchAndPin() async {
            await self.account.fetchAccounts()
            await self.account.waitForSessionPin()
        }
    }

    private static let primary = MockUserAccountData.primaryAccount
    private static let brand = MockUserAccountData.brandAccountWithSigninURL
    private static let secondBrand = UserAccount.from(
        name: "Second Brand", handle: "@secondbrand", brandId: "222222222222222222222", thumbnailURL: nil,
        signinURL: URL(string: "https://www.youtube.com/signin?pageid=222222222222222222222&authuser=0&next=%2F")
    )

    deinit {
        UserDefaults.standard.removeObject(forKey: "selectedBrandId")
    }

    @Test func fetchResolvesSelectedAccount() async {
        let services = await Self.makeServices(accounts: [Self.primary, Self.brand])

        await services.account.fetchAccounts()

        #expect(services.account.accounts == [Self.primary, Self.brand])
        #expect(services.account.currentAccount == Self.primary)
        #expect(services.account.hasBrandAccounts)
        #expect(services.account.didCompleteAccountResolution)
        #expect(SongLikeStatusManager.shared.activeAccountID == services.account.currentAccountScopeID)
    }

    @Test func emptyAccountListExpiresSession() async {
        let services = await Self.makeServices(accounts: [])

        await services.account.fetchAccounts()

        #expect(services.auth.phase == .signedOut(.sessionLost))
        #expect(!services.account.didCompleteAccountResolution)
    }

    @Test func fetchFailureIsReported() async {
        let services = await Self.makeServices(accounts: [Self.primary])
        services.client.shouldThrowError = YTMusicError.apiError(message: "mock failure", code: nil)

        await services.account.fetchAccounts()

        #expect(services.account.lastError != nil)
        #expect(services.account.lastErrorWasFetch)
        #expect(services.account.didCompleteAccountResolution)
        #expect(services.account.currentAccount == nil)
    }

    @Test func identityChangeResetsAccounts() async {
        let services = await Self.makeServices(accounts: [Self.primary])
        await services.account.fetchAccounts()

        services.auth.sessionExpired()

        #expect(services.account.accounts.isEmpty)
        #expect(!services.account.didCompleteAccountResolution)
    }

    @Test func restoredBrandAccountPinsSessionIdentity() async {
        let services = await Self.makeServices(accounts: [Self.primary, Self.brand])
        UserDefaults.standard.set(Self.brand.id, forKey: "selectedBrandId")

        await services.fetchAndPin()

        #expect(services.account.currentAccount == Self.brand)
        #expect(services.account.verifiedAccountId == Self.brand.id)
        #expect(services.webKit.switchedBrandIds == [Self.brand.brandId])
    }

    @Test func failedPinFallsBackToPrimary() async {
        let services = await Self.makeServices(accounts: [Self.primary, Self.brand])
        UserDefaults.standard.set(Self.brand.id, forKey: "selectedBrandId")
        services.webKit.switchErrors = [SessionSwitchError.timedOut]

        await services.fetchAndPin()

        #expect(services.account.currentAccount == Self.primary)
        #expect(services.account.lastError != nil)
        #expect(UserDefaults.standard.string(forKey: "selectedBrandId") == Self.primary.id)
    }

    @Test func switchNavigatesAndPersistsSelection() async throws {
        let services = await Self.makeServices(accounts: [Self.primary, Self.brand])
        await services.account.fetchAccounts()

        try await services.account.switchAccount(to: Self.brand)

        #expect(services.account.currentAccount == Self.brand)
        #expect(services.account.verifiedAccountId == Self.brand.id)
        #expect(services.webKit.switchedBrandIds == [Self.brand.brandId])
        #expect(services.client.resetSessionStateForAccountSwitchCalled)
        #expect(UserDefaults.standard.string(forKey: "selectedBrandId") == Self.brand.id)
    }

    @Test func failedSwitchRollsBackToPreviousAccount() async {
        let services = await Self.makeServices(accounts: [Self.primary, Self.brand])
        await services.fetchAndPin()
        var restoredAt: Int?
        services.account.playbackEvents.onBrowserIdentityChange = { [client = services.client] change, _ in restoredAt = change.to == .reported ? restoredAt ?? client.fetchAccountsListCallCount : restoredAt }
        services.webKit.switchErrors = [SessionSwitchError.timedOut]
        await #expect(throws: SessionSwitchError.self) { try await services.account.switchAccount(to: Self.brand) }

        #expect(restoredAt == 2 && services.account.verifiedAccountId == nil)
        #expect(services.account.currentAccount == Self.primary)
        #expect(services.account.lastError != nil && !services.account.lastErrorWasFetch)
        #expect(UserDefaults.standard.string(forKey: "selectedBrandId") == nil)
    }

    @Test func reselectingUnverifiedCurrentAccountVerifiesIt() async throws {
        let primary = MockUserAccountData.primaryAccount
        let services = await Self.makeServices(accounts: [primary, Self.brand])
        await services.fetchAndPin()
        let signinURL = try #require(URL(string: "https://www.youtube.com/signin?authuser=0&next=%2F"))
        let refreshed = UserAccount.from(name: "Renamed User", handle: primary.handle, brandId: nil, thumbnailURL: primary.thumbnailURL, signinURL: signinURL)
        services.client.accountsListResponse = AccountsListResponse(googleEmail: "test@example.test", accounts: [refreshed, Self.brand], selectedAccountID: refreshed.id)

        try await services.account.switchAccount(to: primary)

        #expect(services.account.verifiedAccountId == primary.id)
        #expect(services.account.lastError == nil)
        #expect(services.webKit.switchedBrandIds == [nil])
    }

    @Test func fetchAfterIdentityChangeDoesNotJoinStaleFetch() async {
        let services = await Self.makeServices(accounts: [Self.primary])
        let started = AsyncGate()
        let release = AsyncGate()
        services.client.accountsListStartedGate = started
        services.client.accountsListReleaseGate = release

        let stale = Task { await services.account.fetchAccounts() }
        await started.wait()
        services.auth.completeLogin(sapisid: "mock-sapisid-rotated")
        await release.open()
        await stale.value
        #expect(await eventually { services.account.didCompleteAccountResolution })

        #expect(services.client.fetchAccountsListCallCount == 2)
        #expect(services.account.accounts == [Self.primary])
    }

    @Test func signOutDuringSwitchAbandonsCommit() async {
        let services = await Self.makeServices(accounts: [Self.primary, Self.brand])
        await services.account.fetchAccounts()
        let release = Self.gateSwitches(services.webKit)

        let fetchCalls = services.client.fetchAccountsListCallCount
        let switching = Task { try await services.account.switchAccount(to: Self.brand) }
        #expect(await eventually { services.webKit.switchedBrandIds.contains(Self.brand.brandId) })
        await services.account.fetchAccounts()
        #expect(services.client.fetchAccountsListCallCount == fetchCalls)
        let signOut = Task { await services.auth.signOut() }
        await release.open()
        await #expect(throws: CancellationError.self) { try await switching.value }
        #expect(await signOut.value)

        #expect(services.account.currentAccount == nil)
        #expect(services.account.verifiedAccountId == nil)
        #expect(UserDefaults.standard.string(forKey: "selectedBrandId") == nil)
    }

    @Test func newerSwitchSupersedesOlderSwitch() async throws {
        let services = await Self.makeServices(accounts: [Self.primary, Self.brand, Self.secondBrand])
        await services.account.fetchAccounts()
        let release = Self.gateSwitches(services.webKit)

        let older = Task { try await services.account.switchAccount(to: Self.brand) }
        #expect(await eventually { services.webKit.switchedBrandIds.contains(Self.brand.brandId) })
        var losses = 0
        services.account.playbackEvents.onBrowserIdentityChange = { change, _ in losses += change.to == .unconfirmed ? 1 : 0 }
        let releaseNewer = AsyncGate()
        services.webKit.switchGate = { await releaseNewer.wait() }
        let newer = Task { try await services.account.switchAccount(to: Self.secondBrand) }
        try await waitUntil { losses > 0 }
        await release.open()
        await #expect(throws: CancellationError.self) { try await older.value }
        #expect(services.account.isLoading)
        await releaseNewer.open()
        try await newer.value

        #expect(services.account.currentAccount == Self.secondBrand)
        #expect(services.account.verifiedAccountId == Self.secondBrand.id)
        #expect(UserDefaults.standard.string(forKey: "selectedBrandId") == Self.secondBrand.id)
    }

    @Test func switchFromGuestModeExitsGuestMode() async throws {
        let services = await Self.makeServices(accounts: [Self.primary, Self.brand])
        await services.account.fetchAccounts()
        await services.auth.enterGuestMode()

        try await services.account.switchAccount(to: Self.brand)

        #expect(!services.auth.isGuestModeEnabled)
        #expect(services.account.currentAccount == Self.brand)
    }

    @Test func favoritesScopeFollowsOwnerEmail() async throws {
        let services = await Self.makeServices(accounts: [Self.primary], email: nil)
        await services.account.fetchAccounts()
        let contentScope = try #require(services.account.currentAccountScopeID)
        #expect(services.account.currentFavoritesScopeID == nil)

        services.client.accountsListResponse = AccountsListResponse(googleEmail: "owner@example.test", accounts: [Self.primary], selectedAccountID: Self.primary.id)
        await services.account.fetchAccounts()
        let ownerScope = try #require(services.account.currentFavoritesScopeID)
        #expect(services.account.currentAccountScopeID == contentScope)

        services.client.accountsListResponse = AccountsListResponse(googleEmail: "different@example.test", accounts: [Self.primary], selectedAccountID: Self.primary.id)
        await services.account.fetchAccounts()
        #expect(services.account.currentFavoritesScopeID == nil)
        #expect(services.account.currentAccountScopeID != contentScope)

        services.client.accountsListResponse = AccountsListResponse(googleEmail: "owner@example.test", accounts: [Self.primary], selectedAccountID: Self.primary.id)
        await services.account.fetchAccounts()
        #expect(services.account.currentFavoritesScopeID == ownerScope)
    }

    @Test func signOutForgetsSelectionWithoutAWindow() async throws {
        let services = await Self.makeServices(accounts: [Self.primary, Self.brand])
        await services.account.fetchAccounts()
        try await services.account.switchAccount(to: Self.brand)
        services.auth.sessionExpired()
        #expect(UserDefaults.standard.string(forKey: "selectedBrandId") == Self.brand.id)

        try #require(await services.auth.signOut())
        #expect(UserDefaults.standard.string(forKey: "selectedBrandId") == nil)
        #expect(services.account.currentAccount == nil)
    }

    private static func gateSwitches(_ webKit: MockWebKitManager) -> AsyncGate {
        let gate = AsyncGate()
        webKit.switchGate = { await withTaskCancellationHandler { await gate.wait() } onCancel: { Task { await gate.open() } } }
        return gate
    }

    static func makeServices(accounts: [UserAccount], email: String? = "test@example.test", selected: String? = "primary") async -> Services {
        UserDefaults.standard.removeObject(forKey: "selectedBrandId")
        let webKit = MockWebKitManager()
        webKit.sapisidValue = "mock-sapisid"
        let auth = AuthService(webKitManager: webKit)
        await auth.checkLoginStatus()
        let client = MockYTMusicClient()
        client.accountsListResponse = AccountsListResponse(googleEmail: email, accounts: accounts, selectedAccountID: selected)
        let account = AccountService(ytMusicClient: client, authService: auth, webKitManager: webKit)
        SongLikeStatusManager.shared.clearCache()
        return Services(account: account, auth: auth, client: client, webKit: webKit)
    }
}

extension AccountServiceTests {
    @Test("A changed owner or selected profile invalidates the saved brand verification", arguments: [false, true])
    func refreshReplacesVerifiedOwner(otherProfileSelected: Bool) async throws {
        let services = await Self.makeServices(accounts: [Self.brand])
        UserDefaults.standard.set(Self.brand.id, forKey: "selectedBrandId")
        await services.fetchAndPin()
        try #require(services.account.verifiedAccountId == Self.brand.id)
        var losses = 0
        services.account.playbackEvents.onBrowserIdentityChange = { change, _ in losses += change.to == .unconfirmed ? 1 : 0 }
        await services.account.fetchAccounts()
        #expect(losses == 0)
        services.client.accountsListResponse = otherProfileSelected
            ? AccountsListResponse(googleEmail: "test@example.test", accounts: [Self.primary, Self.brand], selectedAccountID: Self.primary.id)
            : AccountsListResponse(googleEmail: "different@example.test", accounts: [Self.brand], selectedAccountID: nil)
        await services.fetchAndPin()
        #expect(losses == 1 && services.account.verifiedAccountId == Self.brand.id)
        #expect(services.webKit.switchedBrandIds == [Self.brand.brandId, Self.brand.brandId])
    }

    @Test("Account switches retire old audio and restore playback without a window", arguments: [NativeTrackTransition.Style.gapless, .smooth], [false, true])
    func retireAccountAudio(style: NativeTrackTransition.Style, paused: Bool) async throws {
        try await Self.withAccountPlayback(style) { services, player, audio in
            let incoming = audio.prepared?.incoming
            let release = Self.gateSwitches(services.webKit)
            let switching = Task { try await services.account.switchAccount(to: Self.secondBrand) }
            #expect(await eventually { services.webKit.switchedBrandIds.contains(Self.secondBrand.brandId) })
            #expect(services.account.verifiedAccountId == nil)
            #expect(player.usesCookieFreeDataStore)
            #expect(audio.engine.items().isEmpty)
            #expect(incoming?.items().isEmpty != false)
            #expect(audio.prepared == nil)
            #expect(await eventually { player.isPlaying && player.nativeAudio?.stream?.requiresAccount == false })
            if paused {
                player.transport.pause()
                await player.seek(to: 3)
            }
            await release.open()
            try await switching.value
            #expect(!player.usesCookieFreeDataStore)
            #expect(player.currentTrack?.videoId == "a")
            if paused {
                #expect(player.binding == .deferred(resumeAt: 3))
                #expect(player.state == .paused)
                player.transport.resume()
            }
            #expect(await eventually { player.isPlaying && player.nativeAudio?.stream?.requiresAccount == true })
        }
    }

    @Test("Session expiry keeps active playback on guest audio through reauthentication")
    func reauthenticateDuringPlayback() async throws {
        try await Self.withAccountPlayback(.gapless) { services, player, audio in
            try #require(await eventually { player.progress > 0 })
            let position = player.progress
            let entry = player.nowPlaying?.queuedID

            services.auth.sessionExpired()
            #expect(services.account.verifiedAccountId == nil)
            #expect(audio.engine.items().isEmpty)
            #expect(player.binding.load?.startAt == position)
            try #require(await eventually { player.isPlaying && player.nativeAudio?.stream?.requiresAccount == false })

            services.auth.startLogin()
            await services.account.prepareForReauthentication()
            try #require(await services.auth.prepareLogin())
            await services.auth.completeLoginIfReady()
            try #require(services.auth.hasPersonalAccount)
            try #require(await eventually { services.account.verifiedAccountId == Self.brand.id })
            #expect(await eventually { player.isPlaying && player.progress > position && player.nativeAudio?.stream?.requiresAccount == true })
            #expect(player.nowPlaying?.queuedID == entry)
        }
    }

    @Test("Session expiry preserves Play requested during a paused seek")
    func playDuringSeek() async throws {
        try await Self.withAccountPlayback(.gapless) { services, player, _ in
            player.transport.pause()
            await player.seek(to: 3)
            player.transport.resume()
            services.auth.sessionExpired()
            #expect(player.binding.load?.startAt == 3)
            #expect(await eventually { player.isPlaying && player.progress >= 3 })
        }
    }

    @Test("Guest Mode releases account audio and keeps the account selection")
    func guestModeDuringPlayback() async throws {
        try await Self.withAccountPlayback(.smooth) { services, player, audio in
            let incoming = try #require(audio.prepared?.incoming)
            await services.auth.enterGuestMode()
            #expect(services.account.currentAccount == Self.brand)
            #expect(audio.engine.items().isEmpty)
            #expect(incoming.items().isEmpty)
            #expect(player.nativeAudio == nil)
        }
    }

    @Test("Explicit sign-out retires account audio without restarting playback")
    func signOutDuringPlayback() async throws {
        try await Self.withAccountPlayback(.gapless) { services, player, audio in
            try #require(await services.auth.signOut())
            #expect(audio.engine.items().isEmpty)
            #expect(player.nativeAudio == nil)
            #expect(player.state == .idle)
            #expect(!player.binding.wantsPlayback)
            #expect(player.queue.isEmpty)
        }
    }

    private static func withAccountPlayback(
        _ style: NativeTrackTransition.Style,
        perform: @MainActor (Services, PlayerService, NativeMusicPlayback) async throws -> Void
    ) async throws {
        let services = await Self.makeServices(accounts: [Self.primary, Self.brand, Self.secondBrand])
        UserDefaults.standard.set(Self.brand.id, forKey: "selectedBrandId")
        await services.fetchAndPin()
        try #require(services.account.verifiedAccountId == Self.brand.id)
        let harness = PlayerHarness()
        let player = harness.player
        let url = try TestFixtures.makeSilentAudio(seconds: 10)
        defer { harness.tearDown(removing: url) }
        player.volume = 0
        let video = YouTubePlayerService(playbackController: MockYouTubeWatchPlaybackController())
        AppServices.bindPlayback(auth: services.auth, accounts: services.account, player: player, youtubePlayer: video)
        player.transport.nativeQuality = { .auto }
        player.transport.nativeTransition = { NativeTrackTransition(style: style, seconds: 2) }
        player.transport.resolveAudio = { _, _ in
            services.account.verifiedAccountId == nil ? TestFixtures.audioStream(url) : NativeAudioStream(url: url, bitrate: 256_000, requiresAccount: true)
        }
        await player.playQueue(PlayerHarness.songs("a", "b"), startingAt: 0)
        let audio = try #require(player.nativeAudio)
        try #require(await eventually(timeout: .seconds(5)) { player.isPlaying && audio.prepared != nil })
        try await perform(services, player, audio)
    }
}
