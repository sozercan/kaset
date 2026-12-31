import Foundation
import Observation

@MainActor
@Observable
final class SingleFlight<Value: Sendable> {
    private var task: Task<Value, Never>?

    var isRunning: Bool {
        self.task != nil
    }

    func run(_ operation: @escaping @MainActor () async -> Value) async -> Value {
        if let task {
            return await task.value
        }
        let task = Task { await operation() }
        self.task = task
        let value = await task.value
        if self.task == task {
            self.task = nil
        }
        return value
    }

    func cancel() {
        self.task?.cancel()
        self.task = nil
    }
}
