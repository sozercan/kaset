import Foundation
import Testing
import WebKit
@testable import Kaset

@Suite(.serialized, .tags(.service))
@MainActor
struct SessionNavigatorTests {
    private static let brand = MockUserAccountData.brandAccountWithSigninURL

    @Test("Cold-start fallback stays cookie-free through failed discovery until the saved Brand or primary is confirmed", arguments: [false, true])
    func coldStartFallback(brandAvailable: Bool) async throws {
        let harness = PlayerHarness()
        let player = harness.player
        let webKit = MockWebKitManager()
        webKit.sapisidValue = "mock-session"
        let auth = AuthService(webKitManager: webKit)
        let accounts = AccountService(ytMusicClient: harness.client, authService: auth, webKitManager: webKit)
        let controller = MockYouTubeWatchPlaybackController()
        let video = YouTubePlayerService(playbackController: controller)
        let manager = WebKitManager.makeTestInstance()
        let browser = SingletonPlayerWebView()
        let saved = UserDefaults.standard.string(forKey: "selectedBrandId")
        defer {
            UserDefaults.standard.set(saved, forKey: "selectedBrandId")
            player.transport.stop()
            browser.tearDown()
            harness.tearDown()
        }
        let primary = MockUserAccountData.primaryAccount
        UserDefaults.standard.set(Self.brand.id, forKey: "selectedBrandId")
        var sharedLoads: [Bool] = []
        browser.loadRequest = { view, _ in sharedLoads.append(view.configuration.websiteDataStore === manager.dataStore) }
        browser.bind(player: player, webKitManager: manager)
        player.webPlayer = browser
        AppServices.bindPlayback(auth: auth, accounts: accounts, player: player, youtubePlayer: video)
        #expect(player.usesCookieFreeDataStore)
        await auth.checkLoginStatus()
        try #require(auth.hasPersonalAccount)
        player.transport.nativeQuality = { .auto }
        player.transport.resolveAudio = { _, _ in throw YTMusicError.notAuthenticated }
        player.transport.start(.init(song: TestFixtures.makeSong(id: "a"), entryID: nil, episode: nil), at: 12)
        try #require(await eventually { !sharedLoads.isEmpty })
        #expect(sharedLoads == [false])
        harness.confirm(progress: 12)
        video.play(video: .init(MockYouTubeClient.makeVideo()))
        #expect(controller.cookieFreeStores == [true])
        try await Self.retryColdStart(harness, accounts: accounts, webKit: webKit, profiles: brandAvailable ? [primary, Self.brand] : [primary])
        #expect(accounts.verifiedAccountId == (brandAvailable ? Self.brand.id : nil))
        #expect(await eventually { sharedLoads == [false, true] })
        #expect(harness.load?.startAt == 12)
        #expect(controller.cookieFreeStores == [true, false])
    }

    private static func retryColdStart(_ harness: PlayerHarness, accounts: AccountService, webKit: MockWebKitManager, profiles: [UserAccount]) async throws {
        harness.client.shouldThrowError = URLError(.timedOut)
        await accounts.fetchAccounts()
        try #require(accounts.accountResolutionFailed)
        #expect(harness.player.usesCookieFreeDataStore)
        harness.client.shouldThrowError = nil
        harness.client.accountsListResponse = AccountsListResponse(googleEmail: "first@example.test", accounts: profiles, selectedAccountID: "primary")
        webKit.switchGate = { @MainActor in
            #expect(harness.player.usesCookieFreeDataStore)
        }
        await accounts.fetchAccounts()
        await accounts.waitForSessionPin()
    }

    @Test("A stale account list cannot revoke a completed manual switch")
    func staleListAfterSwitch() async throws {
        let webKit = MockWebKitManager()
        let harness = PlayerHarness()
        let saved = UserDefaults.standard.string(forKey: "selectedBrandId")
        defer {
            UserDefaults.standard.set(saved, forKey: "selectedBrandId")
            harness.tearDown()
        }
        let (_, accounts) = try await harness.verifiedPlayback(webKit: webKit)
        let primary = MockUserAccountData.primaryAccount
        UserDefaults.standard.set(primary.id, forKey: "selectedBrandId")
        harness.client.accountsListResponse = AccountsListResponse(googleEmail: "first@example.test", accounts: [primary, Self.brand], selectedAccountID: primary.id)
        await accounts.fetchAccounts()
        await accounts.waitForSessionPin()
        let started = AsyncGate()
        let release = AsyncGate()
        harness.client.accountsListStartedGate = started
        harness.client.accountsListReleaseGate = release
        let refresh = Task { await accounts.fetchAccounts() }
        await started.wait()
        await #expect(throws: Never.self) { try await accounts.switchAccount(to: Self.brand) }
        let navigations = webKit.switchedBrandIds
        var changes = 0
        let forward = accounts.playbackEvents.onBrowserIdentityChange
        accounts.playbackEvents.onBrowserIdentityChange = { change, continuity in
            changes += 1
            forward?(change, continuity)
        }
        await release.open()
        await refresh.value
        await accounts.waitForSessionPin()
        #expect(accounts.verifiedAccountId == Self.brand.id)
        #expect(changes == 0)
        #expect(webKit.switchedBrandIds == navigations)
    }

    @Test("Reselecting the primary restores WebKit only on fresh server confirmation", arguments: [false, true])
    func reselectPrimary(confirmed: Bool) async throws {
        let webKit = MockWebKitManager()
        let harness = PlayerHarness()
        let saved = UserDefaults.standard.string(forKey: "selectedBrandId")
        defer {
            UserDefaults.standard.set(saved, forKey: "selectedBrandId")
            harness.tearDown()
        }
        let (_, accounts) = try await harness.verifiedPlayback(webKit: webKit)
        let primary = MockUserAccountData.primaryAccount
        UserDefaults.standard.set(primary.id, forKey: "selectedBrandId")
        harness.client.accountsListResponse = AccountsListResponse(googleEmail: "first@example.test", accounts: [primary, Self.brand], selectedAccountID: primary.id)
        await accounts.fetchAccounts()
        await accounts.waitForSessionPin()
        let started = AsyncGate()
        let release = AsyncGate()
        webKit.switchGate = {
            await started.open()
            await withTaskCancellationHandler { await release.wait() } onCancel: { Task { await release.open() } }
        }
        let switchTask = Task { try await accounts.switchAccount(to: Self.brand) }
        await started.wait()
        #expect(harness.player.usesCookieFreeDataStore)
        if !confirmed {
            harness.client.accountsListResponse = AccountsListResponse(googleEmail: "first@example.test", accounts: [MockUserAccountData.minimalAccount], selectedAccountID: nil)
        }
        try await accounts.switchAccount(to: primary)
        await #expect(throws: CancellationError.self) { try await switchTask.value }
        #expect(accounts.currentAccount == primary)
        #expect(accounts.verifiedAccountId == nil)
        #expect(harness.player.usesCookieFreeDataStore == !confirmed)
    }

    enum PrimaryLookup: CaseIterable {
        case confirmed, unselected, missing, timedOut
    }

    @Test("A confirmed primary choice after a failed Brand restore survives refresh", arguments: PrimaryLookup.allCases, [false, true])
    func reselectAfterFallback(lookup: PrimaryLookup, expiredURL: Bool) async throws {
        let harness = PlayerHarness()
        let webKit = MockWebKitManager()
        let saved = UserDefaults.standard.string(forKey: "selectedBrandId")
        defer {
            UserDefaults.standard.set(saved, forKey: "selectedBrandId")
            harness.tearDown()
        }
        let (auth, accounts) = try await harness.verifiedPlayback(webKit: webKit)
        let primary = MockUserAccountData.primaryAccount
        UserDefaults.standard.set(Self.brand.id, forKey: "selectedBrandId")
        let fallback = UserAccount.from(
            name: primary.name, handle: primary.handle, brandId: nil, thumbnailURL: nil,
            signinURL: expiredURL ? URL(string: "https://example.com/primary") : nil
        )
        harness.client.accountsListResponse = AccountsListResponse(googleEmail: "first@example.test", accounts: [fallback, Self.brand], selectedAccountID: nil)
        webKit.switchErrors = [SessionSwitchError.timedOut, SessionSwitchError.timedOut]
        auth.completeLogin(sapisid: "mock-rotated")
        try #require(await eventually { accounts.currentAccount?.isPrimary == true })
        await accounts.waitForSessionPin()
        try #require(harness.player.usesCookieFreeDataStore)
        let confirmed = lookup == .confirmed
        let fresh = confirmed ? primary : MockUserAccountData.minimalAccount
        harness.client.accountsListResponse = AccountsListResponse(googleEmail: "first@example.test", accounts: lookup == .missing ? [Self.brand] : [fresh, Self.brand], selectedAccountID: confirmed ? primary.id : nil)
        harness.client.shouldThrowError = lookup == .timedOut ? URLError(.timedOut) : nil
        let navigations = webKit.switchedBrandIds
        try await accounts.switchAccount(to: primary)
        #expect(webKit.switchedBrandIds == navigations)
        #expect(accounts.verifiedAccountId == nil)
        #expect(harness.player.usesCookieFreeDataStore == !confirmed)
        webKit.switchErrors = []
        harness.client.shouldThrowError = nil
        harness.client.accountsListResponse = AccountsListResponse(googleEmail: "first@example.test", accounts: [fresh, Self.brand], selectedAccountID: confirmed ? primary.id : nil)
        await accounts.fetchAccounts()
        await accounts.waitForSessionPin()
        #expect(accounts.currentAccount?.id == (confirmed ? primary.id : Self.brand.id))
        #expect(!harness.player.usesCookieFreeDataStore)
    }
}

extension SessionNavigatorTests {
    @Test("An omitted selection keeps a verified Brand ahead of the first profile")
    func omittedSelection() async throws {
        let selected = UserAccount.from(
            name: Self.brand.name, handle: Self.brand.handle, brandId: Self.brand.brandId, thumbnailURL: nil, signinURL: Self.brand.signinURL
        )
        let primary = MockUserAccountData.minimalAccount
        let services = await AccountServiceTests.makeServices(accounts: [primary, selected], selected: selected.id)
        defer { UserDefaults.standard.removeObject(forKey: "selectedBrandId") }
        await services.fetchAndPin()
        try #require(services.account.verifiedAccountId == Self.brand.id)
        services.client.accountsListResponse = AccountsListResponse(googleEmail: "test@example.test", accounts: [primary, Self.brand], selectedAccountID: nil)
        await services.fetchAndPin()
        #expect(services.account.currentAccount == Self.brand)
        #expect(services.account.verifiedAccountId == Self.brand.id)
        #expect(services.webKit.switchedBrandIds == [Self.brand.brandId])
    }

    @Test("An empty account list during primary reselection requires reauthentication")
    func emptyReselection() async {
        let primary = MockUserAccountData.primaryAccount
        let services = await AccountServiceTests.makeServices(accounts: [primary])
        defer { UserDefaults.standard.removeObject(forKey: "selectedBrandId") }
        await services.fetchAndPin()
        services.client.accountsListResponse = AccountsListResponse(googleEmail: nil, accounts: [], selectedAccountID: nil)
        await #expect(throws: CancellationError.self) { try await services.account.switchAccount(to: primary) }
        #expect(services.auth.phase == .signedOut(.sessionLost))
        #expect(services.account.currentAccount == nil)
    }

    enum PrimaryRecovery: CaseIterable {
        case confirmed, unselected, empty
    }

    @Test("Automatic primary navigation isolates WebKit until fresh confirmation", arguments: PrimaryRecovery.allCases)
    func failedPrimaryPin(recovery: PrimaryRecovery) async throws {
        let primary = MockUserAccountData.primaryAccount
        let services = await AccountServiceTests.makeServices(accounts: [primary])
        defer { UserDefaults.standard.removeObject(forKey: "selectedBrandId") }
        var shared = false
        services.account.playbackEvents.onBrowserIdentityChange = { change, _ in shared = change.to != .unconfirmed }
        await services.fetchAndPin()
        try #require(shared)
        let unconfirmed = UserAccount.from(
            name: primary.name, handle: primary.handle, brandId: nil, thumbnailURL: nil, signinURL: URL(string: "https://example.com/old")
        )
        services.client.accountsListResponse = AccountsListResponse(googleEmail: "test@example.test", accounts: [unconfirmed], selectedAccountID: nil)
        services.webKit.switchErrors = [SessionSwitchError.timedOut]
        services.webKit.switchGate = { @MainActor [client = services.client] in
            #expect(!shared)
            let refreshed = recovery == .confirmed ? primary : MockUserAccountData.minimalAccount
            client.accountsListResponse = AccountsListResponse(googleEmail: "test@example.test", accounts: recovery == .empty ? [] : [refreshed], selectedAccountID: recovery == .confirmed ? primary.id : nil)
        }
        await services.fetchAndPin()
        #expect(services.webKit.switchedBrandIds == [nil])
        #expect(services.account.verifiedAccountId == nil)
        #expect(shared == (recovery == .confirmed))
        #expect((services.auth.phase == .signedOut(.sessionLost)) == (recovery == .empty))
    }

    @Test("A selected saved Brand takes precedence over an unselected primary after a failed pin", arguments: [false, true])
    func freshSelectedBrand(verified: Bool) async {
        let primary = MockUserAccountData.minimalAccount
        let services = await AccountServiceTests.makeServices(accounts: [primary, Self.brand], selected: nil)
        UserDefaults.standard.set(Self.brand.id, forKey: "selectedBrandId")
        defer { UserDefaults.standard.removeObject(forKey: "selectedBrandId") }
        let fresh = UserAccount.from(
            name: Self.brand.name, handle: Self.brand.handle, brandId: Self.brand.brandId, thumbnailURL: nil, signinURL: URL(string: "https://example.com/new")
        )
        var ready = 0
        services.account.playbackEvents.onBrowserIdentityChange = { change, _ in ready += change.to == .reported ? 1 : 0 }
        services.webKit.switchErrors = [SessionSwitchError.timedOut, verified ? nil : SessionSwitchError.timedOut]
        services.webKit.switchGate = { @MainActor [client = services.client] in
            client.accountsListResponse = AccountsListResponse(googleEmail: "test@example.test", accounts: [primary, fresh], selectedAccountID: fresh.id)
        }
        await services.fetchAndPin()
        #expect(services.account.currentAccount?.id == Self.brand.id)
        #expect(services.account.verifiedAccountId == (verified ? Self.brand.id : nil))
        #expect(services.webKit.switchedBrandIds == [Self.brand.brandId, Self.brand.brandId])
        #expect(ready == 0)
    }

    @Test("Failed primary reselection never replays the cached sign-in URL when recovery cannot refresh it", arguments: [false, true])
    func failedPrimaryReselection(timedOut: Bool) async throws {
        let cached = UserAccount.from(name: "Primary", handle: nil, brandId: nil, thumbnailURL: nil, signinURL: URL(string: "https://example.com/old"))
        let fresh = UserAccount.from(name: "Primary", handle: nil, brandId: nil, thumbnailURL: nil, signinURL: URL(string: "https://example.com/new"))
        let webKit = MockWebKitManager()
        let auth = AuthService(webKitManager: webKit)
        auth.completeLogin(sapisid: "mock-session")
        let client = MockYTMusicClient()
        let accounts = AccountService(ytMusicClient: client, authService: auth, webKitManager: webKit)
        client.accountsListResponse = AccountsListResponse(googleEmail: nil, accounts: [cached], selectedAccountID: cached.id)
        webKit.switchErrors = [SessionSwitchError.timedOut, SessionSwitchError.timedOut]
        await accounts.fetchAccounts()
        await accounts.waitForSessionPin()
        try #require(accounts.verifiedAccountId == nil)
        client.accountsListResponse = AccountsListResponse(googleEmail: nil, accounts: [fresh], selectedAccountID: fresh.id)
        webKit.switchGate = { @MainActor in
            client.shouldThrowError = timedOut ? URLError(.timedOut) : nil
            client.accountsListResponse = AccountsListResponse(googleEmail: nil, accounts: [MockUserAccountData.selectedBrandAccount], selectedAccountID: MockUserAccountData.selectedBrandAccount.id)
        }

        await #expect(throws: SessionSwitchError.self) { try await accounts.switchAccount(to: cached) }

        #expect(webKit.switchedBrandIds == [nil, nil])
        #expect(accounts.verifiedAccountId == nil)
    }

    @Test("A new account choice supersedes both profile lookup and browser navigation", arguments: [false, true])
    func supersededSwitch(duringNavigation: Bool) async {
        let webKit = MockWebKitManager()
        let auth = AuthService(webKitManager: webKit)
        auth.completeLogin(sapisid: "mock-session")
        let client = MockYTMusicClient()
        let accounts = AccountService(ytMusicClient: client, authService: auth, webKitManager: webKit)
        let primary = MockUserAccountData.primaryAccount
        let missingURL = UserAccount.from(name: "Other", handle: nil, brandId: "other", thumbnailURL: nil)
        let saved = UserDefaults.standard.string(forKey: "selectedBrandId")
        defer { UserDefaults.standard.set(saved, forKey: "selectedBrandId") }
        UserDefaults.standard.set(primary.id, forKey: "selectedBrandId")
        client.accountsListResponse = AccountsListResponse(googleEmail: nil, accounts: [primary, Self.brand, missingURL], selectedAccountID: primary.id)
        await accounts.fetchAccounts()
        await accounts.waitForSessionPin()
        let started = AsyncGate()
        let release = AsyncGate()
        if duringNavigation {
            webKit.switchGate = {
                await started.open()
                await withTaskCancellationHandler { await release.wait() } onCancel: { Task { await release.open() } }
                #expect(Task.isCancelled)
            }
        } else {
            let refreshed = UserAccount.from(name: "Primary", handle: nil, brandId: nil, thumbnailURL: nil, signinURL: URL(string: "https://example.com/primary"))
            client.accountsListResponse = AccountsListResponse(googleEmail: nil, accounts: [refreshed, Self.brand], selectedAccountID: refreshed.id)
            client.accountsListStartedGate = started
            client.accountsListReleaseGate = release
        }
        let obsolete = Task { try await accounts.switchAccount(to: duringNavigation ? Self.brand : primary) }
        await started.wait()
        if duringNavigation {
            await #expect(throws: SessionSwitchError.self) { try await accounts.switchAccount(to: missingURL) }
        } else {
            await #expect(throws: Never.self) { try await accounts.switchAccount(to: Self.brand) }
        }
        await release.open()
        await #expect(throws: CancellationError.self) { try await obsolete.value }
        #expect(accounts.currentAccount == (duringNavigation ? primary : Self.brand))
        #expect(webKit.switchedBrandIds == [Self.brand.brandId])
    }

    @Test func attemptReportsNavigationOutcome() async {
        let webKit = MockWebKitManager()
        let navigator = SessionNavigator(webKitManager: webKit)
        webKit.switchErrors = [SessionSwitchError.timedOut]

        #expect(await navigator.attempt(MockUserAccountData.primaryAccount) == false)
        #expect(await navigator.attempt(Self.brand) == false)
        #expect(await navigator.attempt(Self.brand))
        #expect(webKit.switchedBrandIds == [Self.brand.brandId, Self.brand.brandId])
    }

    @Test func switchWithoutSigninURLThrows() async {
        let webKit = MockWebKitManager()
        let navigator = SessionNavigator(webKitManager: webKit)

        await #expect(throws: SessionSwitchError.self) {
            try await navigator.switchIdentity(to: MockUserAccountData.brandAccount)
        }
        #expect(webKit.switchedBrandIds.isEmpty)
    }

    @Test func navigatorWithoutWebKitDoesNothing() async throws {
        let navigator = SessionNavigator(webKitManager: nil)

        #expect(!navigator.isEnabled)
        try await navigator.switchIdentity(to: MockUserAccountData.brandAccount)
        #expect(await navigator.attempt(Self.brand))
    }
}
