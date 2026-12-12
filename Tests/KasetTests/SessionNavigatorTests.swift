import Foundation
import Testing
@testable import Kaset

@Suite(.serialized, .tags(.service))
@MainActor
struct SessionNavigatorTests {
    private static let brand = MockUserAccountData.brandAccountWithSigninURL

    @Test func attemptReportsNavigationOutcome() async {
        let webKit = MockWebKitManager()
        let navigator = SessionNavigator(webKitManager: webKit)
        webKit.switchErrors = [SessionSwitchError.timedOut]

        #expect(await navigator.attempt(MockUserAccountData.primaryAccount) == false)
        #expect(await navigator.attempt(Self.brand) == false)
        #expect(await navigator.attempt(Self.brand))
        #expect(webKit.switchedBrandIds == [Self.brand.brandId, Self.brand.brandId])
    }

    @Test func switchWithoutSigninURLThrows() async {
        let webKit = MockWebKitManager()
        let navigator = SessionNavigator(webKitManager: webKit)

        await #expect(throws: SessionSwitchError.self) {
            try await navigator.switchIdentity(to: MockUserAccountData.brandAccount)
        }
        #expect(webKit.switchedBrandIds.isEmpty)
    }

    @Test func navigatorWithoutWebKitDoesNothing() async throws {
        let navigator = SessionNavigator(webKitManager: nil)

        #expect(!navigator.isEnabled)
        try await navigator.switchIdentity(to: MockUserAccountData.brandAccount)
        #expect(await navigator.attempt(Self.brand))
    }
}
