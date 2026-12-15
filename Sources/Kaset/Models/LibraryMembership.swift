import Foundation

enum LibraryMembership: Hashable {
    case unknown
    case notSaved
    case saved

    init(_ isSaved: Bool) {
        self = isSaved ? .saved : .notSaved
    }

    var isSaved: Bool {
        self == .saved
    }

    func resolved(or fallback: Self) -> Self {
        self == .unknown ? fallback : self
    }
}

extension LibraryMembership: Codable {
    init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        self = try container.decodeNil() ? .unknown : Self(container.decode(Bool.self))
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .unknown: try container.encodeNil()
        case .notSaved: try container.encode(false)
        case .saved: try container.encode(true)
        }
    }
}
