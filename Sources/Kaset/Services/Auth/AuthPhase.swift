import Foundation

enum SignOutReason: Equatable, Sendable {
    case noSession
    case byUser
    case sessionLost
}

indirect enum AuthPhase: Equatable, Sendable {
    case initializing
    case restoreUnavailable
    case cleanupRequired(SignOutReason)
    case signedOut(SignOutReason)
    case signingIn(attempt: UUID, from: AuthPhase)
    case signedIn(sapisid: String, guest: Bool)

    static var uiTest: AuthPhase? {
        guard UITestConfig.isUITestMode else { return nil }
        if UITestConfig.environmentValue(for: UITestConfig.mockLoggedOutKey) == "true" {
            return .signedOut(.noSession)
        }
        return UITestConfig.shouldSkipAuth ? .signedIn(sapisid: "mock-sapisid-for-ui-tests", guest: false) : nil
    }

    var settled: AuthPhase {
        if case let .signingIn(_, from) = self {
            from
        } else {
            self
        }
    }

    var signOutReason: SignOutReason? {
        switch self.settled {
        case let .cleanupRequired(reason), let .signedOut(reason): reason
        case .initializing, .restoreUnavailable, .signingIn, .signedIn: nil
        }
    }

    var isSessionInterrupted: Bool {
        self.settled == .restoreUnavailable || self.signOutReason == .sessionLost
    }

    var actsAsGuest: Bool {
        if case let .signedIn(_, guest) = self.settled {
            guest
        } else {
            self.signOutReason != nil && !self.isSessionInterrupted
        }
    }

    var expired: AuthPhase {
        switch self {
        case .restoreUnavailable: .restoreUnavailable
        case .cleanupRequired: .cleanupRequired(.sessionLost)
        case .initializing, .signedOut, .signingIn, .signedIn: .signedOut(.sessionLost)
        }
    }

    var isSignedIn: Bool {
        if case .signedIn = self {
            true
        } else {
            false
        }
    }

    var hasPersonalAccount: Bool {
        if case .signedIn(_, guest: false) = self {
            true
        } else {
            false
        }
    }

    var isGuestModeEnabled: Bool {
        if case .signedIn(_, guest: true) = self {
            true
        } else {
            false
        }
    }

    var loginAttemptID: UUID? {
        if case let .signingIn(attempt, _) = self {
            attempt
        } else {
            nil
        }
    }

    var sapisid: String? {
        if case let .signedIn(sapisid, _) = self.settled {
            sapisid
        } else {
            nil
        }
    }

    func resolved(restore: CookieRestoreResult, sapisid: String?) -> AuthPhase {
        switch (restore, sapisid) {
        case (.unavailable, _): .restoreUnavailable
        case (.failed, _): .cleanupRequired(.sessionLost)
        case let (.ready, sapisid?): .signedIn(sapisid: sapisid, guest: self.isGuestModeEnabled)
        case (.ready, nil): .signedOut(self.signOutReason ?? .noSession)
        }
    }
}
