import SwiftUI
import Testing
@testable import Kaset

@Suite("Player bar edge")
struct PlayerBarEdgeTests {
    @Test("The system edge effect applies only with Progressive Blur and the current macOS design")
    func systemEffect() {
        var environment = EnvironmentValues()
        #expect(!environment.usesSystemBottomEdgeEffect)
        environment.usesProgressiveBlur = true
        if #available(macOS 26.0, *) {
            #expect(environment.usesSystemBottomEdgeEffect)
        } else {
            #expect(!environment.usesSystemBottomEdgeEffect)
        }
        environment.usesLegacyMacOS15UI = true
        #expect(!environment.usesSystemBottomEdgeEffect)
    }
}
