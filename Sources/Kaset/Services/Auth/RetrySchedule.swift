import Foundation

@MainActor
final class RetrySchedule {
    private let initialDelay: Duration
    private let maximumDelay: Duration
    private var nextDelay: Duration
    private var task: Task<Void, Never>?

    init(initialDelay: Duration = .seconds(5), maximumDelay: Duration = .seconds(300)) {
        self.initialDelay = initialDelay
        self.maximumDelay = maximumDelay
        self.nextDelay = initialDelay
    }

    func schedule(_ operation: @escaping @MainActor () async -> Void) {
        self.task?.cancel()
        let delay = self.nextDelay
        self.nextDelay = min(delay * 2, self.maximumDelay)
        self.task = Task {
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            await operation()
        }
    }

    func reset() {
        self.task?.cancel()
        self.task = nil
        self.nextDelay = self.initialDelay
    }
}
