import Foundation
import Observation

@MainActor
@Observable
@dynamicMemberLookup
final class AuthService {
    enum SessionChange {
        case signedOut, enteredGuestMode
    }

    private(set) var phase: AuthPhase {
        didSet {
            self.onPhaseChange?(oldValue)
            if self.phase.isGuestModeEnabled, oldValue.hasPersonalAccount {
                self.onSessionChange?(.enteredGuestMode)
            }
        }
    }

    @ObservationIgnored var onPhaseChange: (@MainActor (AuthPhase) -> Void)?
    @ObservationIgnored var onSessionChange: (@MainActor (SessionChange) -> Void)?
    private(set) var accountIdentityGeneration: UInt64 = 0
    private(set) var channelSelection = ChannelSelection.unresolved
    private let statusCheck = SingleFlight<Void>()
    private let signOutFlight = SingleFlight<Bool>()
    private let loginCompletion = SingleFlight<Void>()
    @ObservationIgnored private var guestTransition: Task<Void, Never>?
    @ObservationIgnored private var loginRollback: Task<Void, Never>?
    @ObservationIgnored var boundary: AccountBoundary?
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

    var principal: Principal {
        guard self.hasPersonalAccount else { return .nobody }
        let login = self.accountIdentityGeneration
        return switch self.channelSelection {
        case .unresolved: .unresolved(login: login)
        case .failed: .failed(login: login)
        case let .selected(channel, _): .channel(channel, login: login)
        }
    }

    var verifiedPrincipal: Principal? {
        self.principal.channel != nil && self.channelSelection.browserIdentity == .verified ? self.principal : nil
    }

    var playbackDataStore: PlaybackDataStore {
        self.hasPersonalAccount && self.channelSelection.browserIdentity != .unconfirmed ? .shared : .cookieFree
    }

    var canWrite: Bool {
        self.principal.channel != nil
    }

    func requireChannel() throws -> Principal {
        guard self.hasPersonalAccount else { throw YTMusicError.notAuthenticated }
        guard self.principal.channel != nil else { throw YTMusicError.accountUnresolved }
        return self.principal
    }

    func publish(_ selection: ChannelSelection) {
        guard self.channelSelection != selection else { return }
        self.channelSelection = selection
    }

    var startupPhase: AuthPhase? {
        self.settled == .restoreUnavailable || self.statusCheck.isRunning ? nil : self.phase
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

    func confirmStartup(from phase: AuthPhase) async -> Bool {
        guard !Task.isCancelled, self.startupPhase == phase else { return false }
        switch phase {
        case .initializing:
            await self.checkLoginStatus()
            return false
        case .signingIn, .restoreUnavailable:
            return false
        case .cleanupRequired, .signedOut:
            return true
        case .signedIn:
            return !self.signOutFlight.isRunning
        }
    }

    func startLogin() {
        guard !self.signOutFlight.isRunning, self.loginAttemptID == nil else { return }
        self.logger.notice("Starting login flow")
        self.statusCheck.cancel()
        self.phase = .signingIn(attempt: UUID(), from: self.phase)
    }

    func prepareLogin() async -> Bool {
        await self.loginRollback?.value
        guard case let .signingIn(attempt, from) = self.phase else { return false }
        switch from {
        case .restoreUnavailable, .cleanupRequired: return false
        case .initializing, .signedOut, .signingIn, .signedIn: break
        }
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
                    self.phase = .cleanupRequired(Self.reason(leaving: from))
                }
                return false
            }
        }
        guard self.loginAttemptID == attempt, await self.webKitManager.beginLogin(clearingSession: from.isSessionInterrupted) else {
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
        guard case let .signingIn(attempt, _) = self.phase else { return }
        await self.loginCompletion.run { await self.completeLogin(attempt: attempt) }
    }

    func cancelLoginIfNeeded(attempt: UUID? = nil) {
        guard case let .signingIn(current, from) = self.phase, attempt ?? current == current else { return }
        self.logger.notice("Login flow cancelled")
        self.loginCompletion.cancel()
        self.phase = from
        self.loginRollback = Task {
            if await !self.webKitManager.cancelLogin(), self.phase == from {
                let reason = Self.reason(leaving: from)
                let cleared = await self.webKitManager.clearAllData()
                self.applyIdentity(cleared ? .signedOut(reason) : .cleanupRequired(reason))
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
        case let .cleanupRequired(reason):
            self.phase = .cleanupRequired(reason)
            if await self.webKitManager.clearAllData(), self.phase == .cleanupRequired(reason) {
                self.phase = .signedOut(reason)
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
        await self.transitionGuestMode(to: true)
    }

    func exitGuestMode() async {
        await self.transitionGuestMode(to: false)
    }

    func cancelPendingGuestModeTransition() {
        self.guestTransition?.cancel()
    }

    #if DEBUG
        func completeLogin(sapisid: String) {
            guard !self.signOutFlight.isRunning else { return }
            self.statusCheck.cancel()
            self.publishLogin(sapisid: sapisid)
        }
    #endif
}

private extension AuthService {
    static func reason(leaving phase: AuthPhase) -> SignOutReason {
        phase.signOutReason ?? (phase == .initializing ? .noSession : .sessionLost)
    }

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
        if next == .signedOut(.noSession) {
            self.onSessionChange?(.signedOut)
        }
        self.applyIdentity(next)
    }

    func completeLogin(attempt: UUID) async {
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
        self.publishLogin(sapisid: sapisid)
        self.logger.info("Login completed successfully")
    }

    func publishLogin(sapisid: String) {
        self.guestTransition?.cancel()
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
        self.onSessionChange?(.signedOut)
        self.applyIdentity(.signedOut(.byUser))
        await self.boundary?.drain()
        await self.signOutPreparation?()
        let cleared = await self.webKitManager.clearAllData()
        self.clearResponseCaches()
        if !cleared, self.phase == .signedOut(.byUser) {
            self.logger.error("Signed out, but saved sign-in data could not be removed")
            self.phase = .cleanupRequired(.byUser)
        }
        return cleared
    }

    func transitionGuestMode(to guest: Bool) async {
        guard let sapisid = self.sapisid, self.phase == .signedIn(sapisid: sapisid, guest: !guest) else { return }
        self.guestTransition?.cancel()
        let task = Task {
            self.boundary?.willBegin()
            defer { self.boundary?.didEnd() }
            await self.boundary?.drain()
            guard !Task.isCancelled, self.phase == .signedIn(sapisid: sapisid, guest: !guest) else { return }
            self.logger.info("\(guest ? "Entering" : "Leaving") guest mode")
            self.clearResponseCaches()
            self.phase = .signedIn(sapisid: sapisid, guest: guest)
        }
        self.guestTransition = task
        await task.value
    }

    func applyIdentity(_ next: AuthPhase) {
        self.accountIdentityGeneration = UInt64.random(in: 1 ... .max)
        self.channelSelection = .unresolved
        self.phase = next
        self.clearResponseCaches()
    }

    func clearResponseCaches() {
        APICache.shared.invalidateAll()
        URLCache.shared.removeAllCachedResponses()
    }
}
