import XCTest

@MainActor
final class AppLaunchUITests: KasetUITestCase {
    func testAppRunsInUITestMode() {
        app.launch()

        let sidebarItem = app.outlineRows.firstMatch
        XCTAssertTrue(waitForElement(sidebarItem, timeout: 10), "Should skip auth and show main content")
    }

    func testAppDefaultsToHomeView() {
        launchDefault()

        let homeTitle = app.staticTexts["Home"]
        XCTAssertTrue(waitForElement(homeTitle, timeout: 10), "Home should be the default view")
    }

    func testSignInGateShownWhenLoggedOut() {
        if let skipAuthIndex = app.launchArguments.firstIndex(of: "-SkipAuth") {
            app.launchArguments.removeSubrange(skipAuthIndex ... skipAuthIndex + 1)
        }
        app.launchEnvironment["SKIP_AUTH"] = "0"
        app.launchEnvironment["MOCK_LOGGED_OUT"] = "true"
        app.launch()

        let loggedOutState = app.buttons[TestAccessibilityID.SidebarProfile.loggedOutState]
        XCTAssertTrue(
            loggedOutState.waitForExistence(timeout: 15),
            "Logged out state should be visible when not authenticated"
        )
    }
}
