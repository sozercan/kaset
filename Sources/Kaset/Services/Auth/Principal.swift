import Foundation

struct Channel: Hashable, Sendable {
    let id: String
    let brandID: String?
    let scopeID: String
    var ownerID: String?

    var isPrimary: Bool {
        self.brandID == nil
    }
}

enum Principal: Hashable, Sendable {
    case nobody
    case unresolved(login: UInt64)
    case failed(login: UInt64)
    case channel(Channel, login: UInt64)

    var channel: Channel? {
        if case let .channel(channel, _) = self {
            channel
        } else {
            nil
        }
    }

    private var login: UInt64? {
        switch self {
        case .nobody: nil
        case let .unresolved(login), let .failed(login), let .channel(_, login): login
        }
    }

    func continues(_ previous: Principal) -> Bool {
        guard self.login == previous.login else { return false }
        guard let old = previous.channel else { return true }
        return old.scopeID == self.scopeID || (old.ownerID != nil && old.ownerID == self.channel?.ownerID)
    }

    var scopeID: String {
        switch self {
        case .nobody: "guest"
        case .unresolved, .failed: "unresolved"
        case let .channel(channel, _): channel.scopeID
        }
    }
}

enum ChannelSelection: Hashable, Sendable {
    case unresolved
    case failed
    case selected(Channel, BrowserIdentity)

    var channel: Channel? {
        if case let .selected(channel, _) = self {
            channel
        } else {
            nil
        }
    }

    var browserIdentity: BrowserIdentity {
        if case let .selected(_, identity) = self {
            identity
        } else {
            .unconfirmed
        }
    }
}

enum BrowserIdentity: Hashable, Sendable {
    case unconfirmed
    case reported
    case verified
}

struct BrowserIdentityChange {
    let from: BrowserIdentity
    let to: BrowserIdentity

    var replacesDataStore: Bool {
        (self.from == .unconfirmed) != (self.to == .unconfirmed)
    }
}
