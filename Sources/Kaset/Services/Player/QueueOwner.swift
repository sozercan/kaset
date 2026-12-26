import Foundation

enum QueueOwner: Hashable, Codable, RawRepresentable {
    case guest
    case signedIn
    case user(String)

    private static let guestScope = "guest"
    private static let signedInScope = "authenticated"

    init(rawValue: String) {
        let parts = rawValue.split(separator: ":", maxSplits: 1).map(String.init)
        if rawValue == Self.guestScope {
            self = .guest
        } else if parts.count == 2, parts[0] == Self.signedInScope {
            self = .user(parts[1])
        } else {
            self = .signedIn
        }
    }

    var rawValue: String {
        switch self {
        case .guest: Self.guestScope
        case .signedIn: Self.signedInScope
        case let .user(ownerID): "\(Self.signedInScope):\(ownerID)"
        }
    }
}
