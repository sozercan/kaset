import Foundation

indirect enum AuthPhase: Equatable {
    case initializing
    case restoreUnavailable
    case cleanupRequired(reauth: Bool)
    case signedOut(reauth: Bool)
    case signingIn(attempt: UUID, from: AuthPhase)
    case signedIn(sapisid: String, guest: Bool)

    var settled: AuthPhase {
        if case let .signingIn(_, from) = self {
            from
        } else {
            self
        }
    }

    var needsReauth: Bool {
        switch self {
        case .restoreUnavailable: true
        case let .cleanupRequired(reauth), let .signedOut(reauth): reauth
        case let .signingIn(_, from): from.needsReauth
        case .initializing, .signedIn: false
        }
    }

    static var uiTest: AuthPhase? {
        guard UITestConfig.isUITestMode else { return nil }
        if UITestConfig.environmentValue(for: UITestConfig.mockLoggedOutKey) == "true" {
            return .signedOut(reauth: false)
        }
        return UITestConfig.shouldSkipAuth ? .signedIn(sapisid: "mock-sapisid-for-ui-tests", guest: false) : nil
    }

    var expired: AuthPhase {
        switch self {
        case .restoreUnavailable: .restoreUnavailable
        case .cleanupRequired: .cleanupRequired(reauth: true)
        case .initializing, .signedOut, .signingIn, .signedIn: .signedOut(reauth: true)
        }
    }

    var isCookieRestoreUnavailable: Bool {
        self.settled == .restoreUnavailable
    }

    var loginCleanupRequired: Bool {
        if case .cleanupRequired = self.settled {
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

    var loginAttemptID: UUID? {
        if case let .signingIn(attempt, _) = self {
            attempt
        } else {
            nil
        }
    }

    var state: AuthState {
        switch self {
        case .initializing: .initializing
        case .restoreUnavailable, .cleanupRequired, .signedOut: .loggedOut
        case .signingIn: .loggingIn
        case let .signedIn(sapisid, _): .loggedIn(sapisid: sapisid)
        }
    }

    var isGuestModeEnabled: Bool {
        if case .signedIn(_, guest: true) = self {
            true
        } else {
            false
        }
    }

    var sapisid: String? {
        if case let .signedIn(sapisid, _) = self.settled {
            sapisid
        } else {
            nil
        }
    }

    var shouldUseCookieFreePlaybackDataStore: Bool {
        switch self.settled {
        case .restoreUnavailable, .cleanupRequired: true
        case let .signedOut(reauth): !reauth
        case let .signedIn(_, guest): guest
        case .initializing, .signingIn: false
        }
    }

    var shouldPersistGuestPlaybackState: Bool {
        switch self.settled {
        case let .cleanupRequired(reauth), let .signedOut(reauth): !reauth
        case let .signedIn(_, guest): guest
        case .initializing, .restoreUnavailable, .signingIn: false
        }
    }

    func resolved(restore: CookieRestoreResult, sapisid: String?) -> AuthPhase {
        switch (restore, sapisid) {
        case (.unavailable, _): .restoreUnavailable
        case (.failed, _): .cleanupRequired(reauth: true)
        case let (.ready, sapisid?): .signedIn(sapisid: sapisid, guest: self.isGuestModeEnabled)
        case (.ready, nil): .signedOut(reauth: self != .restoreUnavailable && self.needsReauth)
        }
    }
}
