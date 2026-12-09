import Foundation
import Synchronization

final class TripleBuffer<Value> {
    private let slots: UnsafeMutablePointer<Value>
    private let published = Atomic<Int>(0)
    private let reserved = Atomic<Int>(-1)
    private let writerLock = NSLock()
    private var writerSlot = 0
    private var lastRead: Value

    init(_ initial: Value) {
        self.slots = UnsafeMutablePointer<Value>.allocate(capacity: 3)
        self.slots.initialize(repeating: initial, count: 3)
        self.lastRead = initial
    }

    deinit {
        self.slots.deinitialize(count: 3)
        self.slots.deallocate()
    }

    func publish(_ value: Value) {
        self.writerLock.withLock {
            var next = (self.writerSlot + 1) % 3
            if next == self.reserved.load(ordering: .sequentiallyConsistent) {
                next = (next + 1) % 3
            }
            self.slots[next] = value
            self.published.store(next, ordering: .sequentiallyConsistent)
            self.writerSlot = next
        }
    }

    func read(onSlotReserved: (() -> Void)? = nil) -> Value {
        var index = self.published.load(ordering: .acquiring)
        for _ in 0 ..< 4 {
            self.reserved.store(index, ordering: .sequentiallyConsistent)
            let confirmed = self.published.load(ordering: .sequentiallyConsistent)
            if confirmed == index {
                onSlotReserved?()
                self.lastRead = self.slots[index]
                break
            }
            index = confirmed
        }
        self.reserved.store(-1, ordering: .releasing)
        return self.lastRead
    }
}
