import XCTest

@MainActor
final class VideoUITests: KasetUITestCase {
    private var videoWindow: XCUIElement {
        app.windows.matching(NSPredicate(
            format: "identifier == %@ OR label == %@",
            TestAccessibilityID.VideoWindow.container,
            "Video"
        )).firstMatch
    }

    private func skipVideoWindowAssertionsOnMacOS15() throws {
        if #unavailable(macOS 26.0) {
            throw XCTSkip("Video window extraction is covered on macOS 26; macOS 15 CI only validates video control availability.")
        }
    }

    func testVideoKeyboardShortcutTogglesWindow() throws {
        try self.skipVideoWindowAssertionsOnMacOS15()

        launchWithMockPlayerWithVideo(isPlaying: true)

        navigateToHome()

        let videoButton = app.buttons[TestAccessibilityID.PlayerBar.videoButton]
        XCTAssertTrue(waitForHittable(videoButton))
        XCTAssertEqual(videoButton.value as? String ?? "", "Off")

        let mainWindow = app.windows.firstMatch
        XCTAssertTrue(waitForElement(mainWindow, timeout: 5))
        mainWindow.click()
        app.typeKey("v", modifierFlags: [.command, .shift])

        let videoWindow = self.videoWindow
        XCTAssertTrue(
            waitForElement(videoWindow, timeout: 5),
            "Shift+Command+V should open the video window"
        )
        XCTAssertEqual(videoButton.value as? String ?? "", "Playing")

        app.typeKey("v", modifierFlags: [.command, .shift])
        XCTAssertTrue(
            waitForElementToDisappear(videoWindow, timeout: 5),
            "Shift+Command+V should close the video window"
        )
        XCTAssertEqual(videoButton.value as? String ?? "", "Off")
    }
}
