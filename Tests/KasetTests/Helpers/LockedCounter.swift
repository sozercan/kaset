import Synchronization

final class LockedCounter: Sendable {
    private let value = Mutex(0)

    @discardableResult
    func increment() -> Int {
        self.value.withLock { value in
            value += 1
            return value
        }
    }

    var count: Int {
        self.value.withLock { $0 }
    }

    var isEmpty: Bool {
        self.value.withLock { $0 == 0 }
    }
}
