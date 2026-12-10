import Foundation

enum AuthState: Equatable {
    case initializing
    case loggedOut
    case loggingIn
    case loggedIn(sapisid: String)

    var isLoggedIn: Bool {
        if case .loggedIn = self {
            true
        } else {
            false
        }
    }

    var isInitializing: Bool {
        self == .initializing
    }

    var sapisid: String? {
        if case let .loggedIn(sapisid) = self {
            sapisid
        } else {
            nil
        }
    }
}
