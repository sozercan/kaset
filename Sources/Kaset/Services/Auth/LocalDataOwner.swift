import Foundation

enum LocalDataOwner: Hashable, Sendable {
    case unknown
    case guest
    case channel(String)

    var storageID: String? {
        switch self {
        case .unknown: nil
        case .guest: "guest"
        case let .channel(scopeID): scopeID
        }
    }
}

struct UnownedLocalData: Codable, Equatable {
    static let defaultsKey = "localData.ownersBeforeScoping"

    private let ownerIDs: Set<String>
    private let hadLogin: Bool

    init(ownerIDs: Set<String> = [], hadLogin: Bool = false) {
        self.ownerIDs = ownerIDs
        self.hadLogin = hadLogin
    }

    static func recorded(in defaults: UserDefaults, ownerIDs: Set<String>, hadLogin: Bool) -> Self {
        if let data = defaults.data(forKey: self.defaultsKey), let recorded = try? JSONDecoder().decode(Self.self, from: data) {
            return recorded
        }
        let current = Self(ownerIDs: ownerIDs, hadLogin: hadLogin)
        defaults.set(try? JSONEncoder().encode(current), forKey: self.defaultsKey)
        return current
    }

    func belongsToUser(_ ownerID: String) -> Bool {
        self.ownerIDs.isEmpty || self.ownerIDs.contains(ownerID)
    }

    var belongsToGuest: Bool {
        !self.hadLogin
    }
}
