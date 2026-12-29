import Foundation
import Testing
@testable import Kaset

@Suite(.serialized, .tags(.api))
struct RetryPolicyTests {
    @Test(
        "Delay doubles from the base delay up to the cap",
        arguments: [
            (1.0, 16.0, [1.0, 2.0, 4.0, 8.0, 16.0]),
            (0.5, 10.0, [0.5, 1.0, 2.0]),
            (1.0, 8.0, [1.0, 2.0, 4.0, 8.0, 8.0, 8.0]),
        ]
    )
    func delay(baseDelay: Double, maxDelay: Double, expected: [Double]) {
        let policy = RetryPolicy(maxAttempts: 10, baseDelay: baseDelay, maxDelay: maxDelay)
        #expect(expected.indices.map { policy.delay(for: $0) } == expected)
        #expect(policy.delay(for: 10) == maxDelay)
    }

    @Test("Execute succeeds on first attempt")
    @MainActor
    func executeSuccess() async throws {
        let policy = RetryPolicy(maxAttempts: 3, baseDelay: 0.01, maxDelay: 0.1)

        var callCount = 0
        let result = try await policy.execute {
            callCount += 1
            return "success"
        }

        #expect(result == "success")
        #expect(callCount == 1)
    }

    @Test("Execute retries and eventually succeeds")
    @MainActor
    func executeSuccessAfterRetries() async throws {
        let policy = RetryPolicy(maxAttempts: 3, baseDelay: 0.01, maxDelay: 0.1)

        var callCount = 0
        let result = try await policy.execute {
            callCount += 1
            if callCount < 3 {
                throw YTMusicError.networkError(underlying: URLError(.timedOut))
            }
            return "success"
        }

        #expect(result == "success")
        #expect(callCount == 3)
    }

    @Test("Execute fails after max attempts")
    @MainActor
    func executeFailsAfterMaxAttempts() async {
        let policy = RetryPolicy(maxAttempts: 3, baseDelay: 0.01, maxDelay: 0.1)

        var callCount = 0
        do {
            _ = try await policy.execute { () -> String in
                callCount += 1
                throw YTMusicError.networkError(underlying: URLError(.timedOut))
            }
            Issue.record("Should have thrown")
        } catch {
            #expect(callCount == 3)
            guard case YTMusicError.networkError = error else {
                Issue.record("Wrong error type: \(error)")
                return
            }
        }
    }

    @Test("Auth and cancellation errors surface at once without a retry", arguments: [
        (YTMusicError.authExpired as any Error, YTMusicError.authExpired as any Error),
        (YTMusicError.notAuthenticated, YTMusicError.notAuthenticated),
        (CancellationError(), CancellationError()),
        (URLError(.cancelled), CancellationError()),
    ])
    @MainActor
    func executeDoesNotRetry(thrown: any Error, expected: any Error) async {
        let policy = RetryPolicy(maxAttempts: 3, baseDelay: 0.01, maxDelay: 0.1)

        var callCount = 0
        let error = await #expect(throws: (any Error).self) {
            _ = try await policy.execute { () -> String in
                callCount += 1
                throw thrown
            }
        }
        #expect(callCount == 1)
        #expect(error.map { String(describing: $0) } == String(describing: expected))
    }
}
