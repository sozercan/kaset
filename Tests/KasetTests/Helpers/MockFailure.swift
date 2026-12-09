import Foundation

@MainActor
final class MockFailure {
    var error: (any Error)?

    static func sleep(_ delay: Duration?) async {
        guard let delay else { return }
        try? await Task.sleep(for: delay)
    }

    func check() throws {
        if let error = self.error {
            throw error
        }
    }
}
