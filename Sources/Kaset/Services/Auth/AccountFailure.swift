import Foundation

struct AccountFailure: Equatable {
    let id = UUID()
    let error: any Error
    let isFetch: Bool

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.id == rhs.id
    }
}
