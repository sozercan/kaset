import Foundation
import Testing
import WebKit
@testable import Kaset

@Suite("Deferred restoration home preload", .serialized, .tags(.service))
@MainActor
struct DeferredRestorationHomePreloadTests {
    @Test("Music fallback after native teardown starts without a window and uses the recovery session", arguments: [false, true])
    func fallbackWithoutWindow(expired: Bool) async throws {
        let harness = PlayerHarness()
        let player = harness.player
        let (auth, accounts) = try await harness.verifiedPlayback()
        let manager = WebKitManager.makeTestInstance()
        let browser = SingletonPlayerWebView()
        var requests: [URL?] = []
        browser.loadRequest = { _, request in requests.append(request.url) }
        browser.bind(player: player, webKitManager: manager)
        player.webPlayer = browser
        defer {
            player.transport.stop()
            browser.tearDown()
            harness.tearDown()
        }
        let container = NSView()
        if expired {
            browser.ensureInHierarchy(container: container)
        }
        player.transport.nativeQuality = { .auto }
        player.transport.resolveAudio = { _, _ in throw YTMusicError.notAuthenticated }
        player.transport.start(.init(song: TestFixtures.makeSong(id: "a"), entryID: nil, episode: nil), at: 12)
        try #require(browser.webView == nil)
        if expired {
            auth.sessionExpired()
            #expect(accounts.verifiedAccountId == nil)
        }
        try #require(await eventually { browser.webView != nil })
        let view = try #require(browser.webView)
        #expect(view.superview == nil)
        #expect((view.configuration.websiteDataStore !== manager.dataStore) == expired)
        #expect(view.configuration.userContentController.userScripts.isEmpty == false)
        #expect(player.binding.load?.startAt == 12)
        browser.ensureInHierarchy(container: container)
        #expect(view.superview === container)
        #expect(browser.webView === view)
        #expect(requests == [SingletonPlayerWebView.watchURL(videoId: "a")])
    }

    @Test("WebKit restores a confirmed primary after expiry, including a retried lookup", arguments: [false, true], [false, true])
    func webSessionRecovery(paused: Bool, retry: Bool) async throws {
        let harness = PlayerHarness()
        let player = harness.player
        let (auth, accounts) = try await harness.verifiedPlayback()
        let manager = WebKitManager.makeTestInstance()
        let browser = SingletonPlayerWebView()
        var sharedLoads: [Bool] = []
        browser.loadRequest = { view, _ in sharedLoads.append(view.configuration.websiteDataStore === manager.dataStore) }
        browser.bind(player: player, webKitManager: manager)
        player.webPlayer = browser
        defer {
            player.transport.stop()
            browser.tearDown()
            harness.tearDown()
        }
        await player.playQueue(PlayerHarness.songs("a"), startingAt: 0)
        harness.confirm(progress: 27)
        let original = try #require(browser.webView)
        if paused {
            player.transport.pause()
        }
        auth.sessionExpired()
        #expect(browser.webView !== original)
        #expect(sharedLoads == (paused ? [true] : [true, false]))
        #expect(player.progress == 27)
        #expect(player.binding.wantsPlayback == !paused)
        try await Self.restorePrimary(harness, auth: auth, accounts: accounts, retry: retry)
        #expect(!accounts.accountResolutionFailed)
        #expect(accounts.verifiedAccountId == nil)
        #expect(browser.webView?.configuration.websiteDataStore === manager.dataStore)
        if paused {
            #expect(player.binding == .deferred(resumeAt: 27))
            player.transport.resume()
        }
        #expect(sharedLoads == (paused ? [true, true] : [true, false, true]))
        #expect(player.binding.load?.startAt == 27)
    }

    private static func restorePrimary(_ harness: PlayerHarness, auth: AuthService, accounts: AccountService, retry: Bool) async throws {
        harness.client.accountsListResponse = AccountsListResponse(googleEmail: "first@example.test", accounts: [MockUserAccountData.primaryAccount], selectedAccountID: "primary")
        if retry {
            harness.client.shouldThrowError = URLError(.timedOut)
            auth.startLogin()
            try #require(await auth.prepareLogin())
            await auth.completeLoginIfReady()
            try #require(auth.hasPersonalAccount)
            try #require(await eventually { !accounts.isLoading && accounts.lastErrorWasFetch })
            accounts.clearError()
            #expect(accounts.lastError == nil && accounts.accountResolutionFailed)
            #expect(accounts.verifiedAccountId == nil)
            #expect(harness.player.usesCookieFreeDataStore)
            harness.client.shouldThrowError = nil
            await accounts.fetchAccounts()
        } else {
            auth.completeLogin(sapisid: "mock-new-session")
            #expect(harness.player.usesCookieFreeDataStore)
        }
        try #require(await eventually { accounts.currentAccount?.isPrimary == true })
        await accounts.waitForSessionPin()
    }

    @Test("WebKit follows switches to and from a primary profile without a sign-in URL", arguments: [false, true])
    func primaryAfterBrandRemoval(automatic: Bool) async throws {
        let harness = PlayerHarness()
        let webKit = MockWebKitManager()
        let saved = UserDefaults.standard.string(forKey: "selectedBrandId")
        defer {
            UserDefaults.standard.set(saved, forKey: "selectedBrandId")
            harness.tearDown()
        }
        let (auth, accounts) = try await harness.verifiedPlayback(webKit: webKit)
        await harness.player.playQueue(PlayerHarness.songs("a"), startingAt: 0)
        harness.confirm(progress: 15)
        let primary = MockUserAccountData.primaryAccount
        harness.client.accountsListResponse = AccountsListResponse(googleEmail: "first@example.test", accounts: [primary], selectedAccountID: primary.id)
        await accounts.fetchAccounts()
        await accounts.waitForSessionPin()
        #expect(auth.hasPersonalAccount && accounts.currentAccount == primary)
        #expect(accounts.verifiedAccountId == nil)
        #expect(!harness.player.usesCookieFreeDataStore)
        #expect(harness.load?.startAt == 15 && harness.load?.wantsPlayback == true)

        let brand = MockUserAccountData.brandAccountWithSigninURL
        let original = try #require(harness.load?.token)
        UserDefaults.standard.set(primary.id, forKey: "selectedBrandId")
        harness.client.accountsListResponse = AccountsListResponse(googleEmail: "first@example.test", accounts: [primary, brand], selectedAccountID: primary.id)
        await accounts.fetchAccounts()
        await accounts.waitForSessionPin()
        #expect(harness.load?.token == original)
        webKit.switchGate = { @MainActor in
            #expect(harness.player.usesCookieFreeDataStore)
            #expect(harness.load?.token != original)
            #expect(harness.load?.startAt == 15)
        }
        if automatic {
            harness.client.accountsListResponse = AccountsListResponse(googleEmail: "first@example.test", accounts: [brand], selectedAccountID: nil)
            await accounts.fetchAccounts()
            await accounts.waitForSessionPin()
        } else {
            try await accounts.switchAccount(to: brand)
        }
        #expect(accounts.verifiedAccountId == brand.id)
        #expect(!harness.player.usesCookieFreeDataStore)
        #expect(harness.load?.startAt == 15)
    }

    @Test("After a failed brand switch, only a still-selected primary can restore WebKit", arguments: [false, true], [false, true])
    func primaryAfterFailedPin(stillSelected: Bool, freshLogin: Bool) async throws {
        let harness = PlayerHarness()
        let webKit = MockWebKitManager()
        let (auth, accounts) = try await harness.verifiedPlayback(webKit: webKit)
        let brand = MockUserAccountData.brandAccountWithSigninURL
        let primary = MockUserAccountData.primaryAccount
        let saved = UserDefaults.standard.string(forKey: "selectedBrandId")
        defer {
            UserDefaults.standard.set(saved, forKey: "selectedBrandId")
            harness.tearDown()
        }
        await harness.player.playQueue(PlayerHarness.songs("a"), startingAt: 0)
        harness.confirm(progress: 15)
        UserDefaults.standard.set(brand.id, forKey: "selectedBrandId")
        harness.client.accountsListResponse = AccountsListResponse(googleEmail: "first@example.test", accounts: [primary, brand], selectedAccountID: primary.id)
        webKit.switchErrors = [SessionSwitchError.timedOut]
        var recoveryToken: String?
        webKit.switchGate = { @MainActor in
            #expect(harness.player.usesCookieFreeDataStore)
            recoveryToken = harness.load?.token
            if !stillSelected {
                harness.client.accountsListResponse = AccountsListResponse(googleEmail: "first@example.test", accounts: [MockUserAccountData.selectedBrandAccount], selectedAccountID: MockUserAccountData.selectedBrandAccount.id)
            }
        }
        if freshLogin {
            auth.sessionExpired()
        }
        auth.completeLogin(sapisid: "mock-rotated")
        try #require(await eventually { accounts.currentAccount == (stillSelected ? primary : MockUserAccountData.selectedBrandAccount) })
        await accounts.waitForSessionPin()
        #expect(accounts.lastError != nil)
        #expect(accounts.verifiedAccountId == nil)
        #expect(harness.player.usesCookieFreeDataStore == !stillSelected)
        #expect((harness.load?.token != recoveryToken) == stillSelected)
        #expect(harness.load?.startAt == 15)
        #expect(harness.load?.wantsPlayback == true)
        #expect(UserDefaults.standard.string(forKey: "selectedBrandId") == (stillSelected ? primary.id : brand.id))
        if !stillSelected {
            webKit.switchGate = nil
            await Self.retrySavedBrand(harness, accounts: accounts, brand: brand)
        }
    }

    @Test("Superseded account recovery cannot reload the new session", arguments: [false, true])
    func staleSwitchRecovery(duringNavigation: Bool) async throws {
        let harness = PlayerHarness()
        let webKit = MockWebKitManager()
        let (auth, accounts) = try await harness.verifiedPlayback(webKit: webKit)
        let brand = MockUserAccountData.brandAccountWithSigninURL
        let primary = UserAccount.from(name: "Primary", handle: nil, brandId: nil, thumbnailURL: nil, signinURL: URL(string: "https://example.com/primary"))
        let saved = UserDefaults.standard.string(forKey: "selectedBrandId")
        defer {
            UserDefaults.standard.set(saved, forKey: "selectedBrandId")
            harness.tearDown()
        }
        UserDefaults.standard.set(brand.id, forKey: "selectedBrandId")
        harness.client.accountsListResponse = AccountsListResponse(googleEmail: "first@example.test", accounts: [brand, primary], selectedAccountID: nil)
        await accounts.fetchAccounts()
        await harness.player.playQueue(PlayerHarness.songs("a"), startingAt: 0)
        harness.confirm(progress: 15)
        webKit.switchErrors = [SessionSwitchError.timedOut]
        let recovery = Self.gateRecovery(webKit: webKit, client: harness.client, duringNavigation: duringNavigation)
        let old = Task { try await accounts.switchAccount(to: primary) }
        await recovery.started.wait()
        if duringNavigation {
            harness.client.accountsListResponse = AccountsListResponse(googleEmail: "first@example.test", accounts: [MockUserAccountData.primaryAccount], selectedAccountID: "primary")
            auth.completeLogin(sapisid: "mock-rotated")
            #expect(await eventually { accounts.currentAccount?.isPrimary == true })
            await accounts.waitForSessionPin()
        } else {
            await #expect(throws: Never.self) { try await accounts.switchAccount(to: primary) }
        }
        let load = harness.load?.token
        let navigations = webKit.switchedBrandIds
        await recovery.release.open()
        await #expect(throws: CancellationError.self) { try await old.value }
        #expect(accounts.currentAccount?.isPrimary == true)
        #expect(accounts.verifiedAccountId == (duringNavigation ? nil : primary.id))
        #expect(accounts.lastError == nil)
        #expect(webKit.switchedBrandIds == navigations)
        #expect(load != nil && harness.load?.token == load)
    }

    private static func gateRecovery(webKit: MockWebKitManager, client: MockYTMusicClient, duringNavigation: Bool) -> (started: AsyncGate, release: AsyncGate) {
        let started = AsyncGate()
        let release = AsyncGate()
        if duringNavigation {
            webKit.switchGate = { @MainActor [weak webKit] in
                guard webKit?.switchedBrandIds.last == MockUserAccountData.brandAccountWithSigninURL.brandId else { return }
                await started.open()
                await withTaskCancellationHandler {
                    await release.wait()
                } onCancel: {
                    Task { await release.open() }
                }
                #expect(Task.isCancelled)
            }
        } else {
            client.accountsListStartedGate = started
            client.accountsListReleaseGate = release
        }
        return (started, release)
    }
}

extension DeferredRestorationHomePreloadTests {
    private static func retrySavedBrand(_ harness: PlayerHarness, accounts: AccountService, brand: UserAccount) async {
        harness.client.accountsListResponse = AccountsListResponse(googleEmail: "first@example.test", accounts: [MockUserAccountData.minimalAccount, brand], selectedAccountID: nil)
        await accounts.fetchAccounts()
        await accounts.waitForSessionPin()
        #expect(accounts.verifiedAccountId == brand.id)
        #expect(!harness.player.usesCookieFreeDataStore)
    }

    @Test("Failed login cleanup keeps expired music isolated until the next profile is confirmed")
    func retryExpiredLogin() async throws {
        let harness = PlayerHarness()
        defer { harness.tearDown() }
        let webKit = MockWebKitManager()
        let (auth, accounts) = try await harness.verifiedPlayback(webKit: webKit)
        await harness.player.playQueue(PlayerHarness.songs("a"), startingAt: 0)
        harness.confirm(progress: 15)
        auth.sessionExpired()
        auth.startLogin()
        try #require(await auth.prepareLogin())
        webKit.cancelLoginResult = false
        webKit.clearAllDataResult = false
        auth.cancelLoginIfNeeded()
        try #require(await eventually { auth.phase == .cleanupRequired(.sessionLost) })
        webKit.clearAllDataResult = true
        await auth.retryRecovery()
        #expect(harness.player.usesCookieFreeDataStore)
        let release = AsyncGate()
        harness.client.accountsListReleaseGate = release
        auth.startLogin()
        try #require(await auth.prepareLogin())
        await auth.completeLoginIfReady()
        #expect(auth.hasPersonalAccount)
        #expect(harness.player.usesCookieFreeDataStore)
        await release.open()
        try #require(await eventually { accounts.verifiedAccountId != nil })
        #expect(!harness.player.usesCookieFreeDataStore)
        #expect(harness.load?.startAt == 15)
    }

    private static func restoredPlayer(_ song: Song, defaults: UserDefaults) -> PlayerService {
        let source = PlayerService()
        source.queuePersistenceDefaults = defaults
        source.playbackQueue = PlaybackQueue(songs: [song])
        source.currentTrack = song
        source.progress = 42
        source.duration = 180
        source.session.save()
        let player = PlayerService()
        player.queuePersistenceDefaults = defaults
        player.session.restore()
        return player
    }

    @Test("Authenticated deferred restoration mounts Home without loading the saved video")
    func authenticatedDeferredRestorationMountsHomeWithoutLoadingSavedVideo() throws {
        let suite = "DeferredRestoration.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let restoredSong = TestFixtures.makeSong(id: "restored-mount-video")
        let playerService = Self.restoredPlayer(restoredSong, defaults: defaults)

        #expect(playerService.binding == .deferred(resumeAt: 42))
        #expect(playerService.isPendingRestoredLoadDeferred)
        #expect(playerService.pendingPlayVideoId == restoredSong.videoId)
        #expect(playerService.state == .paused)
        #expect(!MainWindow.shouldMountPersistentPlayer(
            isLoggedIn: false,
            pendingVideoId: playerService.pendingPlayVideoId,
            isPendingRestoredLoadDeferred: playerService.isPendingRestoredLoadDeferred,
            showVideo: playerService.showVideo
        ))
        #expect(MainWindow.shouldMountPersistentPlayer(
            isLoggedIn: true,
            pendingVideoId: playerService.pendingPlayVideoId,
            isPendingRestoredLoadDeferred: playerService.isPendingRestoredLoadDeferred,
            showVideo: playerService.showVideo
        ))
    }

    @Test("Auth data-store rebuild leaves a deferred restored video unloaded")
    func authDataStoreRebuildLeavesDeferredRestoredVideoUnloaded() async throws {
        let suite = "DeferredRestoration.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let singleton = SingletonPlayerWebView()
        defer { singleton.tearDown() }
        let restoredSong = Song(id: "restored-song", title: "Restored Song", artists: [], duration: 180, videoId: "restored-video")
        let playerService = Self.restoredPlayer(restoredSong, defaults: defaults)
        playerService.setYTMusicClient(MockYTMusicClient())
        let auth = AuthService(webKitManager: MockWebKitManager())
        await auth.checkLoginStatus()
        playerService.setAuthService(auth)
        playerService.webPlayer = singleton
        let webKitManager = WebKitManager.makeTestInstance()
        singleton.bind(player: playerService, webKitManager: webKitManager)
        let container = NSView()
        singleton.ensureInHierarchy(container: container)
        let guest = try #require(singleton.webView)
        #expect(guest.configuration.websiteDataStore !== webKitManager.dataStore)

        auth.signIn(sapisid: "mock-sapisid", identity: .reported)
        playerService.session.enterBrowserSession()
        let webView = try #require(singleton.webView)

        #expect(webView.superview === container)
        #expect(webView.configuration.websiteDataStore === webKitManager.dataStore)
        #expect(playerService.isPendingRestoredLoadDeferred)
        #expect(playerService.pendingPlayVideoId == "restored-video")
        #expect(webView.url == nil)
    }
}
