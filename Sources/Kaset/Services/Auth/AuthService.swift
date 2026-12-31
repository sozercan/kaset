import Foundation
import Observation

@MainActor
@Observable
@dynamicMemberLookup
final class AuthService {
    typealias State = AuthState

    enum SessionChange {
        case signedOut, enteredGuestMode
        case dataStoreChanged(cookieFree: Bool)
    }

    private(set) var phase: AuthPhase {
        didSet {
            self.onPhaseChange?(oldValue)
            if self.phase.isGuestModeEnabled, oldValue.hasPersonalAccount {
                self.onSessionChange?(.enteredGuestMode)
            } else if self.phase.loginCleanupRequired, !oldValue.loginCleanupRequired {
                self.onSessionChange?(.dataStoreChanged(cookieFree: true))
            } else if self.phase.hasPersonalAccount, !oldValue.hasPersonalAccount, oldValue != .initializing {
                self.onSessionChange?(.dataStoreChanged(cookieFree: false))
            }
        }
    }

    @ObservationIgnored var onPhaseChange: (@MainActor (AuthPhase) -> Void)?
    @ObservationIgnored var onSessionChange: (@MainActor (SessionChange) -> Void)?
    private(set) var accountIdentityGeneration: UInt64 = 0
    private(set) var didSignOut = false
    private let statusCheck = SingleFlight<Void>()
    private let signOutFlight = SingleFlight<Bool>()
    private let loginCompletion = SingleFlight<Void>()
    @ObservationIgnored private var guestTransition: Task<Void, Never>?
    @ObservationIgnored private var loginRollback: Task<Void, Never>?
    @ObservationIgnored private var boundary: AccountBoundary?
    @ObservationIgnored var signOutPreparation: (@MainActor () async -> Void)?
    private let webKitManager: any WebKitManagerProtocol
    private let logger = DiagnosticsLogger.auth

    init(webKitManager: any WebKitManagerProtocol = WebKitManager.shared) {
        self.webKitManager = webKitManager
        self.phase = AuthPhase.uiTest ?? .initializing
    }

    subscript<Value>(dynamicMember keyPath: KeyPath<AuthPhase, Value>) -> Value {
        self.phase[keyPath: keyPath]
    }

    var startupState: State? {
        self.isCookieRestoreUnavailable || self.statusCheck.isRunning ? nil : self.state
    }

    func setAccountBoundaryHandlers(
        willBegin: @escaping @MainActor () -> Void,
        didEnd: @escaping @MainActor () -> Void,
        drain: @escaping @MainActor () async -> Void
    ) {
        self.boundary = AccountBoundary(willBegin: willBegin, didEnd: didEnd, drain: drain)
    }

    func checkLoginStatus() async {
        guard !Task.isCancelled else { return }
        if self.signOutFlight.isRunning {
            _ = await self.signOutFlight.run { true }
            return
        }
        switch self.phase {
        case .signingIn, .cleanupRequired:
            return
        case .initializing, .restoreUnavailable, .signedOut, .signedIn:
            await self.statusCheck.run { await self.resolveStatus() }
        }
    }

    func checkLoginStatusForStartup(expectedState: State) async -> Bool {
        guard !Task.isCancelled, self.startupState == expectedState else { return false }
        if expectedState == .initializing {
            await self.checkLoginStatus()
        }
        return expectedState == .loggedOut || (expectedState.isLoggedIn && !self.signOutFlight.isRunning)
    }

    func startLogin() {
        guard !self.signOutFlight.isRunning, self.loginAttemptID == nil else { return }
        self.logger.notice("Starting login flow")
        self.statusCheck.cancel()
        self.phase = .signingIn(attempt: UUID(), from: self.phase)
    }

    func prepareLogin() async -> Bool {
        await self.loginRollback?.value
        guard case let .signingIn(attempt, from) = self.phase,
              from != .restoreUnavailable, !self.loginCleanupRequired
        else { return false }
        switch await self.webKitManager.waitForInitialCookieRestore() {
        case .ready:
            break
        case .unavailable:
            if self.loginAttemptID == attempt {
                self.phase = .restoreUnavailable
            }
            return false
        case .failed:
            guard await self.webKitManager.clearAllData() else {
                if self.loginAttemptID == attempt {
                    self.phase = .cleanupRequired(reauth: from.needsReauth)
                }
                return false
            }
        }
        guard self.loginAttemptID == attempt, await self.webKitManager.beginLogin(clearingSession: from.needsReauth) else {
            self.cancelLoginIfNeeded(attempt: attempt)
            return false
        }
        guard self.loginAttemptID == attempt else {
            if self.loginAttemptID == nil {
                _ = await self.webKitManager.cancelLogin()
            }
            return false
        }
        return true
    }

    func completeLoginIfReady() async {
        guard case let .signingIn(attempt, from) = self.phase else { return }
        await self.loginCompletion.run { await self.completeLogin(attempt: attempt, from: from) }
    }

    func cancelLoginIfNeeded(attempt: UUID? = nil) {
        guard case let .signingIn(current, from) = self.phase, attempt ?? current == current else { return }
        self.logger.notice("Login flow cancelled")
        self.loginCompletion.cancel()
        self.phase = from
        self.loginRollback = Task {
            if await !self.webKitManager.cancelLogin(), self.phase == from {
                let reauth = from.needsReauth || self.sapisid != nil
                let cleared = await self.webKitManager.clearAllData()
                self.applyIdentity(cleared ? .signedOut(reauth: reauth) : .cleanupRequired(reauth: reauth))
            }
            self.loginRollback = nil
            if self.phase == .initializing {
                await self.checkLoginStatus()
            }
        }
    }

    func retryRecovery() async {
        switch self.phase.settled {
        case .restoreUnavailable:
            self.phase = .restoreUnavailable
            await self.checkLoginStatus()
        case let .cleanupRequired(reauth):
            self.phase = .cleanupRequired(reauth: reauth)
            if await self.webKitManager.clearAllData(), self.phase == .cleanupRequired(reauth: reauth) {
                self.phase = .signedOut(reauth: reauth)
            }
        case .initializing, .signedOut, .signingIn, .signedIn:
            return
        }
    }

    func sessionExpired() {
        self.cancelLoginIfNeeded()
        self.statusCheck.cancel()
        self.guestTransition?.cancel()
        self.boundary?.willBegin()
        defer { self.boundary?.didEnd() }
        self.logger.warning("Session expired, requiring re-authentication")
        SongLikeStatusManager.shared.clearCache()
        self.applyIdentity(self.phase.expired)
    }

    func sessionExpired(ifIdentityGenerationMatches generation: UInt64) {
        guard generation == self.accountIdentityGeneration else { return }
        self.sessionExpired()
    }

    @discardableResult
    func signOut() async -> Bool {
        self.logger.notice("Signing out user")
        self.statusCheck.cancel()
        self.guestTransition?.cancel()
        return await self.signOutFlight.run { await self.performSignOut() }
    }

    func enterGuestMode() async {
        await self.transitionGuestMode(to: true, activeAccountID: nil)
    }

    func exitGuestMode(activeAccountID: String? = nil) async {
        await self.transitionGuestMode(to: false, activeAccountID: activeAccountID)
    }

    func cancelPendingGuestModeTransition() {
        self.guestTransition?.cancel()
    }

    #if DEBUG
        func completeLogin(sapisid: String) {
            guard !self.signOutFlight.isRunning else { return }
            self.statusCheck.cancel()
            self.publishLogin(sapisid: sapisid, from: self.phase.settled)
        }
    #endif
}

private extension AuthService {
    func resolveStatus() async {
        let restore = AuthPhase.uiTest == nil ? await self.webKitManager.waitForInitialCookieRestore() : .ready
        let sapisid = restore == .ready ? await self.webKitManager.getSAPISID() : nil
        guard !Task.isCancelled else { return }
        let next = AuthPhase.uiTest ?? self.phase.resolved(restore: restore, sapisid: sapisid)
        guard let identity = self.sapisid, identity != next.sapisid else {
            self.phase = next
            return
        }
        await self.boundary?.drained()
        guard !Task.isCancelled else { return }
        if next == .signedOut(reauth: false) {
            self.onSessionChange?(.signedOut)
        }
        self.applyIdentity(next)
    }

    func completeLogin(attempt: UUID, from: AuthPhase) async {
        guard await self.webKitManager.readyLoginSession() != nil, self.loginAttemptID == attempt else { return }
        self.boundary?.willBegin()
        defer { self.boundary?.didEnd() }
        await self.boundary?.drain()
        guard self.loginAttemptID == attempt else { return }
        guard let sapisid = await self.webKitManager.commitLogin(), self.loginAttemptID == attempt else {
            self.logger.error("Login cookies could not be persisted; rolling back")
            self.cancelLoginIfNeeded(attempt: attempt)
            return
        }
        self.publishLogin(sapisid: sapisid, from: from)
        self.logger.info("Login completed successfully")
    }

    func publishLogin(sapisid: String, from: AuthPhase) {
        self.guestTransition?.cancel()
        if case .signedIn(_, guest: true) = from {
            SongLikeStatusManager.shared.setActiveAccountID(nil)
            FavoritesManager.shared.exitGuestMode()
        }
        self.applyIdentity(.signedIn(sapisid: sapisid, guest: false))
    }

    func performSignOut() async -> Bool {
        guard await self.webKitManager.invalidateAuthCookieRestoration() else {
            self.logger.error("Could not persist sign-out intent")
            return false
        }
        self.cancelLoginIfNeeded()
        self.boundary?.willBegin()
        defer { self.boundary?.didEnd() }
        self.didSignOut = true
        self.onSessionChange?(.signedOut)
        self.applyIdentity(.signedOut(reauth: false))
        await self.boundary?.drain()
        await self.signOutPreparation?()
        let cleared = await self.webKitManager.clearAllData()
        self.clearResponseCaches()
        if !cleared, self.phase == .signedOut(reauth: false) {
            self.logger.error("Signed out, but saved sign-in data could not be removed")
            self.phase = .cleanupRequired(reauth: false)
        }
        return cleared
    }

    func transitionGuestMode(to guest: Bool, activeAccountID: String?) async {
        guard let sapisid = self.sapisid, self.phase == .signedIn(sapisid: sapisid, guest: !guest) else { return }
        self.guestTransition?.cancel()
        let task = Task {
            self.boundary?.willBegin()
            defer { self.boundary?.didEnd() }
            await self.boundary?.drain()
            guard !Task.isCancelled, self.phase == .signedIn(sapisid: sapisid, guest: !guest) else { return }
            self.logger.info("\(guest ? "Entering" : "Leaving") guest mode")
            self.clearResponseCaches()
            SongLikeStatusManager.shared.setActiveAccountID(guest ? SongLikeStatusManager.guestAccountID : activeAccountID)
            if guest {
                FavoritesManager.shared.enterGuestMode()
            } else {
                FavoritesManager.shared.exitGuestMode()
            }
            self.phase = .signedIn(sapisid: sapisid, guest: guest)
        }
        self.guestTransition = task
        await task.value
    }

    func applyIdentity(_ next: AuthPhase) {
        self.accountIdentityGeneration = UInt64.random(in: 1 ... .max)
        self.phase = next
        self.clearResponseCaches()
    }

    func clearResponseCaches() {
        APICache.shared.invalidateAll()
        URLCache.shared.removeAllCachedResponses()
    }
}
