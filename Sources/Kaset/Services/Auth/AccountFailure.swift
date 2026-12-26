import Foundation

struct AccountFailure: Equatable {
    let id = UUID()
    let error: any Error
    let isFetch: Bool

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.id == rhs.id
    }
}

extension AccountService {
    var lastError: (any Error)? {
        self.failure?.error
    }

    var lastErrorWasFetch: Bool {
        self.failure?.isFetch ?? false
    }

    var errorSequence: UUID? {
        self.failure?.id
    }
}
