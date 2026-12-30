import Testing
@testable import Kaset

@Suite("YouTube watch regressions")
@MainActor
struct YouTubeWatchRegressionTests {
    @Test("Ask player offsets are rounded milliseconds, clamped without trapping", arguments: [
        (12.3456, 12346), (-42, 0), (.greatestFiniteMagnitude, .max), (.nan, 0), (.infinity, 0), (-.infinity, 0),
    ] as [(Double, Int64)])
    func askPlayerOffset(progress: Double, milliseconds: Int64) {
        #expect(YouTubeAskPlayerOffset.milliseconds(for: progress) == milliseconds)
    }
}
