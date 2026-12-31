import Foundation
import Testing
@testable import Kaset

@Suite(.serialized, .tags(.service))
@MainActor
struct AuthServiceTests {
    struct StartupCase: Sendable {
        let restore: CookieRestoreResult
        let sapisid: String?
        let expected: AuthService.State
    }

    @Test(arguments: [
        StartupCase(restore: .ready, sapisid: "mock-sapisid", expected: .loggedIn(sapisid: "mock-sapisid")),
        StartupCase(restore: .ready, sapisid: nil, expected: .loggedOut),
        StartupCase(restore: .unavailable, sapisid: "mock-sapisid", expected: .loggedOut),
        StartupCase(restore: .failed, sapisid: "mock-sapisid", expected: .loggedOut),
    ])
    func startupResolvesRestoreResult(_ startup: StartupCase) async {
        let webKit = MockWebKitManager()
        webKit.waitForInitialCookieRestoreResult = startup.restore
        webKit.sapisidValue = startup.sapisid
        let auth = AuthService(webKitManager: webKit)

        await auth.checkLoginStatus()

        #expect(auth.state == startup.expected)
        #expect(auth.isCookieRestoreUnavailable == (startup.restore == .unavailable))
        #expect(auth.loginCleanupRequired == (startup.restore == .failed))
    }

    @Test func loginCommitsAndRotatesIdentity() async {
        let (auth, webKit) = await Self.makeService(sapisid: nil)
        let identity = auth.accountIdentityGeneration

        auth.startLogin()
        #expect(auth.state == .loggingIn)
        #expect(await auth.prepareLogin())
        await auth.completeLoginIfReady()

        #expect(auth.state == .loggedIn(sapisid: "candidate-session"))
        #expect(auth.accountIdentityGeneration != identity)
        #expect(webKit.calls == ["beginLogin", "commitLogin"])
    }

    enum ReadyReadInterruption: CaseIterable {
        case none, replaced, cancelled
    }

    @Test(arguments: ReadyReadInterruption.allCases)
    func loginRechecksAttemptAfterReadyCookieRead(_ interruption: ReadyReadInterruption) async throws {
        let (auth, webKit) = await Self.makeService(sapisid: nil)
        auth.startLogin()
        let attempt = try #require(auth.loginAttemptID)
        #expect(await auth.prepareLogin())
        let entered = AsyncGate()
        let release = AsyncGate()
        webKit.readyLoginSessionGate = {
            await entered.open()
            await release.wait()
        }

        let completion = Task { await auth.completeLoginIfReady() }
        await entered.wait()
        switch interruption {
        case .none:
            break
        case .replaced:
            auth.cancelLoginIfNeeded(attempt: attempt)
            auth.startLogin()
            #expect(auth.loginAttemptID != attempt)
        case .cancelled:
            auth.cancelLoginIfNeeded(attempt: attempt)
        }
        await release.open()
        await completion.value
        await Self.settle(auth)

        #expect(auth.state.isLoggedIn == (interruption == .none))
        #expect(webKit.calls.contains("commitLogin") == (interruption == .none))
    }

    @Test func reauthenticationClearsSessionAndCancelRestoresIt() async {
        let (auth, webKit) = await Self.makeService(sapisid: "mock-sapisid")
        auth.sessionExpired()
        #expect(auth.needsReauth)

        auth.startLogin()
        let attempt = auth.loginAttemptID
        #expect(await auth.prepareLogin())
        auth.cancelLoginIfNeeded(attempt: attempt)
        await Self.settle(auth)

        #expect(webKit.calls == ["beginLogin(clearing)", "cancelLogin"])
        #expect(auth.loginAttemptID == nil)
        #expect(auth.needsReauth)
    }

    @Test func failedCommitRollsBackToPreviousPhase() async {
        let (auth, webKit) = await Self.makeService(sapisid: nil)
        webKit.commitLoginResult = false

        auth.startLogin()
        #expect(await auth.prepareLogin())
        await auth.completeLoginIfReady()
        await Self.settle(auth)

        #expect(auth.state == .loggedOut)
        #expect(webKit.calls == ["beginLogin", "commitLogin", "cancelLogin"])
    }

    @Test func failedRollbackClearsDataOrRequiresCleanup() async {
        let (auth, webKit) = await Self.makeService(sapisid: nil)
        webKit.cancelLoginResult = false
        webKit.clearAllDataResult = false

        auth.startLogin()
        #expect(await auth.prepareLogin())
        auth.cancelLoginIfNeeded()
        await Self.settle(auth)
        #expect(auth.loginCleanupRequired)

        webKit.clearAllDataResult = true
        await auth.retryRecovery()
        #expect(!auth.loginCleanupRequired)
        #expect(auth.state == .loggedOut)
    }

    @Test func unavailableRestoreDefersLogin() async {
        let (auth, webKit) = await Self.makeService(sapisid: nil)
        webKit.waitForInitialCookieRestoreResult = .unavailable

        auth.startLogin()
        #expect(await auth.prepareLogin() == false)

        #expect(auth.isCookieRestoreUnavailable)
        #expect(auth.loginAttemptID == nil)
        #expect(!webKit.calls.contains("beginLogin"))
    }

    @Test func signOutPersistsIntentBeforeClearing() async {
        let (auth, webKit) = await Self.makeService(sapisid: "mock-sapisid")
        var callsWhenPrepared: [String] = []
        auth.signOutPreparation = { callsWhenPrepared = webKit.calls }
        APICache.shared.set("auth-test-key", "cached", ttl: 60)

        #expect(await auth.signOut())

        #expect(auth.state == .loggedOut)
        #expect(auth.didSignOut)
        #expect(!auth.needsReauth)
        #expect(callsWhenPrepared == ["invalidate"])
        #expect(webKit.calls == ["invalidate", "clearAllData"])
        #expect(APICache.shared.get("auth-test-key", as: String.self) == nil)
    }

    @Test func statusCheckDuringPendingClearStaysSignedOut() async {
        let (auth, webKit) = await Self.makeService(sapisid: "mock-sapisid")
        let started = AsyncGate()
        let release = AsyncGate()
        webKit.clearAllDataGate = {
            await started.open()
            await release.wait()
        }

        let signOut = Task { await auth.signOut() }
        await started.wait()
        auth.startLogin()
        let status = Task { await auth.checkLoginStatus() }
        await release.open()
        #expect(await signOut.value)
        await status.value

        #expect(auth.state == .loggedOut)
        #expect(auth.loginAttemptID == nil)
        #expect(!webKit.calls.contains("beginLogin"))
    }

    @Test func signOutKeepsSessionWhenIntentCannotPersist() async {
        let (auth, webKit) = await Self.makeService(sapisid: "mock-sapisid")
        webKit.invalidateResult = false

        #expect(await auth.signOut() == false)

        #expect(auth.state == .loggedIn(sapisid: "mock-sapisid"))
        #expect(!auth.didSignOut)
    }

    @Test func signOutClearFailureRequiresCleanup() async {
        let (auth, webKit) = await Self.makeService(sapisid: "mock-sapisid")
        webKit.clearAllDataResult = false

        #expect(await auth.signOut() == false)

        #expect(auth.loginCleanupRequired)
        #expect(auth.shouldUseCookieFreePlaybackDataStore)
    }

    @Test func sessionExpiredOnlyForMatchingIdentity() async {
        let (auth, _) = await Self.makeService(sapisid: "mock-sapisid")
        let identity = auth.accountIdentityGeneration

        auth.sessionExpired(ifIdentityGenerationMatches: identity &+ 1)
        #expect(auth.state.isLoggedIn)

        auth.sessionExpired(ifIdentityGenerationMatches: identity)
        #expect(auth.state == .loggedOut)
        #expect(auth.needsReauth)
        #expect(auth.accountIdentityGeneration != identity)
    }

    @Test func guestModeTogglesWithoutChangingAuthentication() async {
        let (auth, _) = await Self.makeService(sapisid: "mock-sapisid")

        await auth.enterGuestMode()
        #expect(auth.isGuestModeEnabled)
        #expect(!auth.hasPersonalAccount)
        #expect(auth.shouldUseCookieFreePlaybackDataStore)

        await auth.exitGuestMode()
        #expect(auth.hasPersonalAccount)
        #expect(auth.state == .loggedIn(sapisid: "mock-sapisid"))
    }

    private static func makeService(sapisid: String?) async -> (AuthService, MockWebKitManager) {
        let webKit = MockWebKitManager()
        webKit.sapisidValue = sapisid
        let auth = AuthService(webKitManager: webKit)
        await auth.checkLoginStatus()
        return (auth, webKit)
    }

    private static func settle(_: AuthService) async {
        for _ in 0 ..< 100 {
            await Task.yield()
        }
    }
}
