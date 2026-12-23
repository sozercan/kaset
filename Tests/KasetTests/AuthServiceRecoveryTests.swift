import Foundation
import Testing
@testable import Kaset

@Suite(.serialized, .tags(.service))
@MainActor
struct AuthServiceRecoveryTests {
    struct Gate {
        let started = AsyncGate()
        let release = AsyncGate()

        var body: @Sendable () async -> Void {
            { [started, release] in
                await started.open()
                await release.wait()
            }
        }
    }

    @Test func reauthClearFailureRequiresCleanup() async {
        let (auth, webKit) = await Self.makeService(sapisid: "mock-sapisid")
        auth.sessionExpired()
        webKit.waitForInitialCookieRestoreResult = .failed
        webKit.clearAllDataResult = false

        auth.startLogin()

        #expect(await auth.prepareLogin() == false)
        #expect(auth.phase == .cleanupRequired(.sessionLost))
        #expect(webKit.calls == ["clearAllData"])
    }

    @Test func beginLoginFailureRestoresPreviousPhase() async {
        let (auth, webKit) = await Self.makeService(sapisid: nil)
        webKit.beginLoginResult = false

        auth.startLogin()

        #expect(await auth.prepareLogin() == false)
        #expect(await auth.prepareLogin() == false)
        #expect(auth.phase == .signedOut(.noSession))
        #expect(webKit.calls == ["beginLogin", "cancelLogin"])
    }

    @Test func attemptReplacedDuringCleanupIsAbandoned() async {
        let (auth, webKit) = await Self.makeService(sapisid: nil)
        webKit.waitForInitialCookieRestoreResult = .failed
        let gate = Gate()
        webKit.clearAllDataGate = gate.body
        auth.startLogin()
        let first = auth.loginAttemptID

        let prepare = Task { await auth.prepareLogin() }
        await gate.started.wait()
        auth.cancelLoginIfNeeded()
        auth.startLogin()
        await gate.release.open()

        #expect(await prepare.value == false)
        #expect(auth.loginAttemptID != nil)
        #expect(auth.loginAttemptID != first)
        #expect(!webKit.calls.contains("beginLogin"))
    }

    @Test(arguments: [false, true])
    func attemptChangedDuringBeginLoginIsAbandoned(replaced: Bool) async {
        let (auth, webKit) = await Self.makeService(sapisid: nil)
        let gate = Gate()
        webKit.beginLoginGate = gate.body
        auth.startLogin()

        let prepare = Task { await auth.prepareLogin() }
        await gate.started.wait()
        auth.cancelLoginIfNeeded()
        if replaced {
            auth.startLogin()
        }
        await gate.release.open()

        #expect(await prepare.value == false)
        #expect((auth.loginAttemptID != nil) == replaced)
        #expect(webKit.calls.filter { $0 == "cancelLogin" }.count == (replaced ? 1 : 2))
    }

    @Test func retryRecoveryResolvesUnavailableRestore() async {
        let (auth, webKit) = await Self.makeService(sapisid: "mock-sapisid", restore: .unavailable)
        #expect(auth.startupPhase == nil)
        #expect(await auth.confirmStartup(from: .signedOut(.noSession)) == false)

        auth.startLogin()
        #expect(await auth.prepareLogin() == false)
        webKit.waitForInitialCookieRestoreResult = .ready
        await auth.retryRecovery()

        #expect(auth.phase == .signedIn(sapisid: "mock-sapisid", guest: false))
        #expect(auth.startupPhase == auth.phase)
        #expect(webKit.calls.isEmpty)
    }

    @Test func failedCleanupRetryStaysRequired() async {
        let (auth, webKit) = await Self.makeService(sapisid: nil, restore: .failed)
        webKit.clearAllDataResult = false

        await auth.checkLoginStatus()
        await auth.retryRecovery()

        #expect(auth.phase == .cleanupRequired(.sessionLost))
        #expect(webKit.calls == ["clearAllData"])
    }

    @Test func retryRecoveryIgnoresSignedInSession() async {
        let (auth, webKit) = await Self.makeService(sapisid: "mock-sapisid")

        await auth.retryRecovery()

        #expect(auth.phase == .signedIn(sapisid: "mock-sapisid", guest: false))
        #expect(webKit.calls.isEmpty)
    }

    @Test func startupPhaseWaitsForStatusCheck() async {
        let webKit = MockWebKitManager()
        webKit.sapisidValue = "mock-sapisid"
        let gate = Gate()
        webKit.getSAPISIDGate = gate.body
        let auth = AuthService(webKitManager: webKit)
        #expect(auth.phase == .initializing)
        #expect(await auth.confirmStartup(from: .signedOut(.noSession)) == false)

        let check = Task { await auth.confirmStartup(from: .initializing) }
        await gate.started.wait()
        #expect(auth.startupPhase == nil)
        await gate.release.open()

        #expect(await check.value == false)
        #expect(auth.startupPhase == .signedIn(sapisid: "mock-sapisid", guest: false))
        #expect(await auth.confirmStartup(from: auth.phase))
    }

    @Test func signedOutStartupProceeds() async {
        let (auth, _) = await Self.makeService(sapisid: nil)

        #expect(await auth.confirmStartup(from: .signedOut(.noSession)))
        #expect(auth.sapisid == nil)
    }

    @Test func loginCancelledBeforeStartupResolvesStatus() async {
        let webKit = MockWebKitManager()
        webKit.sapisidValue = "mock-sapisid"
        let auth = AuthService(webKitManager: webKit)

        auth.startLogin()
        auth.cancelLoginIfNeeded()

        #expect(await auth.prepareLogin() == false)
        #expect(auth.phase == .signedIn(sapisid: "mock-sapisid", guest: false))
    }

    @Test func identityRotationDrainsAccountBoundary() async {
        let (auth, webKit) = await Self.makeService(sapisid: "mock-sapisid")
        var events: [String] = []
        auth.boundary = AccountBoundary(
            willBegin: { events.append("begin") },
            didEnd: { events.append("end") },
            drain: { events.append("drain") }
        )
        let generation = auth.accountIdentityGeneration

        await auth.checkLoginStatus()
        #expect(auth.accountIdentityGeneration == generation)
        #expect(events.isEmpty)

        webKit.sapisidValue = "mock-sapisid-rotated"
        await auth.checkLoginStatus()
        #expect(auth.phase == .signedIn(sapisid: "mock-sapisid-rotated", guest: false))
        #expect(auth.accountIdentityGeneration != generation)
        #expect(events == ["begin", "drain", "end"])
    }

    @Test func loginFromGuestModeLeavesGuestMode() async {
        let (auth, _) = await Self.makeService(sapisid: "mock-sapisid")
        await auth.enterGuestMode()

        auth.startLogin()
        #expect(await auth.prepareLogin())
        await auth.completeLoginIfReady()

        #expect(auth.phase == .signedIn(sapisid: "candidate-session", guest: false))
        #expect(!auth.isGuestModeEnabled)
    }

    private static func makeService(sapisid: String?, restore: CookieRestoreResult = .ready) async -> (AuthService, MockWebKitManager) {
        let webKit = MockWebKitManager()
        webKit.sapisidValue = sapisid
        webKit.waitForInitialCookieRestoreResult = restore
        let auth = AuthService(webKitManager: webKit)
        await auth.checkLoginStatus()
        return (auth, webKit)
    }
}
