import Testing
@testable import Kaset

@Suite("Accessibility identifiers")
struct AccessibilityIdentifiersTests {
    @Test("Player windows are auxiliary; missing and unrelated identifiers are not")
    func auxiliaryWindows() {
        #expect(AccessibilityID.isAuxiliaryPlayerWindowIdentifier(AccessibilityID.VideoWindow.container))
        #expect(AccessibilityID.isAuxiliaryPlayerWindowIdentifier(AccessibilityID.MiniPlayer.container))
        #expect(AccessibilityID.isAuxiliaryPlayerWindowIdentifier(AccessibilityID.YouTubeContent.videoWindow))
        #expect(!AccessibilityID.isAuxiliaryPlayerWindowIdentifier(nil))
        #expect(!AccessibilityID.isAuxiliaryPlayerWindowIdentifier(""))
        #expect(!AccessibilityID.isAuxiliaryPlayerWindowIdentifier("unrelated.window"))
    }
}
