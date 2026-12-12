import Foundation

enum VideoAvailability: Hashable {
    case unresolved
    case unavailable
    case available

    init(_ hasVideo: Bool) {
        self = hasVideo ? .available : .unavailable
    }

    func resolved(or fallback: Self) -> Self {
        self == .unresolved ? fallback : self
    }
}

extension VideoAvailability: Codable {
    init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        self = try container.decodeNil() ? .unresolved : Self(container.decode(Bool.self))
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .unresolved: try container.encodeNil()
        case .unavailable: try container.encode(false)
        case .available: try container.encode(true)
        }
    }
}
