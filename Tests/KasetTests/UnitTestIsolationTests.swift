import Testing
@testable import Kaset

@Suite(.tags(.service))
struct UnitTestIsolationTests {
    @Test("The unit test host is detected so the app skips side effects")
    func detectsUnitTestHost() {
        #expect(UITestConfig.isRunningUnitTests)
        #expect(!UITestConfig.isUITestMode)
    }
}
