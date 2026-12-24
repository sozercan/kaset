import Foundation
import Testing
@testable import Kaset

@Suite(.serialized, .tags(.service))
@MainActor
struct AuthServiceTests {
    struct StartupCase: Sendable {
        let restore: CookieRestoreResult
        let sapisid: String?
        let expected: AuthPhase
    }

    @Test(arguments: [
        StartupCase(restore: .ready, sapisid: "mock-sapisid", expected: .signedIn(sapisid: "mock-sapisid", guest: false)),
        StartupCase(restore: .ready, sapisid: nil, expected: .signedOut(.noSession)),
        StartupCase(restore: .unavailable, sapisid: "mock-sapisid", expected: .restoreUnavailable),
        StartupCase(restore: .failed, sapisid: "mock-sapisid", expected: .cleanupRequired(.sessionLost)),
    ])
    func startupResolvesRestoreResult(_ startup: StartupCase) async {
        let webKit = MockWebKitManager()
        webKit.waitForInitialCookieRestoreResult = startup.restore
        webKit.sapisidValue = startup.sapisid
        let auth = AuthService(webKitManager: webKit)

        await auth.checkLoginStatus()

        #expect(auth.phase == startup.expected)
    }

    @Test func loginCommitsAndRotatesIdentity() async {
        let (auth, webKit) = await Self.makeService(sapisid: nil)
        let identity = auth.accountIdentityGeneration

        auth.startLogin()
        #expect(auth.loginAttemptID != nil)
        #expect(await auth.prepareLogin())
        await auth.completeLoginIfReady()

        #expect(auth.phase == .signedIn(sapisid: "candidate-session", guest: false))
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

        #expect(auth.isSignedIn == (interruption == .none))
        #expect(webKit.calls.contains("commitLogin") == (interruption == .none))
    }

    @Test func reauthenticationClearsSessionAndCancelRestoresIt() async {
        let (auth, webKit) = await Self.makeService(sapisid: "mock-sapisid")
        auth.sessionExpired()
        #expect(auth.phase == .signedOut(.sessionLost))

        auth.startLogin()
        let attempt = auth.loginAttemptID
        #expect(await auth.prepareLogin())
        auth.cancelLoginIfNeeded(attempt: attempt)
        await Self.settle(auth)

        #expect(webKit.calls == ["beginLogin(clearing)", "cancelLogin"])
        #expect(auth.loginAttemptID == nil)
        #expect(auth.phase == .signedOut(.sessionLost))
    }

    @Test func failedCommitRollsBackToPreviousPhase() async {
        let (auth, webKit) = await Self.makeService(sapisid: nil)
        webKit.commitLoginResult = false

        auth.startLogin()
        #expect(await auth.prepareLogin())
        await auth.completeLoginIfReady()
        await Self.settle(auth)

        #expect(auth.phase == .signedOut(.noSession))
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
        #expect(auth.phase == .cleanupRequired(.noSession))

        webKit.clearAllDataResult = true
        await auth.retryRecovery()
        #expect(auth.phase == .signedOut(.noSession))
    }

    @Test func unavailableRestoreDefersLogin() async {
        let (auth, webKit) = await Self.makeService(sapisid: nil)
        webKit.waitForInitialCookieRestoreResult = .unavailable

        auth.startLogin()
        #expect(await auth.prepareLogin() == false)

        #expect(auth.phase == .restoreUnavailable)
        #expect(!webKit.calls.contains("beginLogin"))
    }

    @Test func signOutPersistsIntentBeforeClearing() async {
        let (auth, webKit) = await Self.makeService(sapisid: "mock-sapisid")
        var callsWhenPrepared: [String] = []
        auth.signOutPreparation = { callsWhenPrepared = webKit.calls }
        APICache.shared.set("auth-test-key", "cached", ttl: 60)

        #expect(await auth.signOut())

        #expect(auth.phase == .signedOut(.byUser))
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

        #expect(auth.phase == .signedOut(.byUser))
        #expect(auth.loginAttemptID == nil)
        #expect(!webKit.calls.contains("beginLogin"))
    }

    @Test func signOutKeepsSessionWhenIntentCannotPersist() async {
        let (auth, webKit) = await Self.makeService(sapisid: "mock-sapisid")
        webKit.invalidateResult = false

        #expect(await auth.signOut() == false)

        #expect(auth.phase == .signedIn(sapisid: "mock-sapisid", guest: false))
    }

    @Test func signOutClearFailureRequiresCleanup() async {
        let (auth, webKit) = await Self.makeService(sapisid: "mock-sapisid")
        webKit.clearAllDataResult = false

        #expect(await auth.signOut() == false)

        #expect(auth.phase == .cleanupRequired(.byUser))
        #expect(auth.playbackDataStore == .cookieFree)

        webKit.clearAllDataResult = true
        await auth.retryRecovery()
        #expect(auth.phase == .signedOut(.byUser))
        #expect(!auth.isSessionInterrupted && auth.actsAsGuest)
    }

    @Test func sessionExpiredOnlyForMatchingIdentity() async {
        let (auth, _) = await Self.makeService(sapisid: "mock-sapisid")
        let identity = auth.accountIdentityGeneration

        auth.sessionExpired(ifIdentityGenerationMatches: identity &+ 1)
        #expect(auth.isSignedIn)

        auth.sessionExpired(ifIdentityGenerationMatches: identity)
        #expect(auth.phase == .signedOut(.sessionLost))
        #expect(auth.accountIdentityGeneration != identity)
    }

    @Test func guestModeTogglesWithoutChangingAuthentication() async {
        let (auth, _) = await Self.makeService(sapisid: "mock-sapisid")

        await auth.enterGuestMode()
        #expect(auth.isGuestModeEnabled)
        #expect(!auth.hasPersonalAccount)
        #expect(auth.playbackDataStore == .cookieFree)

        await auth.exitGuestMode()
        #expect(auth.hasPersonalAccount)
        #expect(auth.phase == .signedIn(sapisid: "mock-sapisid", guest: false))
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
