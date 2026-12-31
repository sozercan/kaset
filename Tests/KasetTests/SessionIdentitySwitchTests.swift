import Foundation
import Testing
@testable import Kaset

@Suite(.tags(.service))
@MainActor
struct SessionIdentitySwitchTests {
    @Test(
        "Google account challenges require interactive confirmation",
        arguments: [
            "https://accounts.google.com/v3/signin/challenge/pk/presend",
            "https://accounts.google.com/InteractiveLogin",
            "https://ACCOUNTS.google.com/ServiceLogin",
        ]
    )
    func challengeRequiresConfirmation(_ address: String) {
        #expect(SessionIdentitySwitch.requiresConfirmation(URL(string: address)))
    }

    @Test(
        "YouTube and lookalike hosts do not require confirmation",
        arguments: [
            "https://www.youtube.com/",
            "https://music.youtube.com/",
            "https://accounts.google.com.example.com/signin",
            "https://evilaccounts.google.com/signin",
            "http://accounts.google.com/signin",
        ]
    )
    func otherHostsDoNotRequireConfirmation(_ address: String) {
        #expect(!SessionIdentitySwitch.requiresConfirmation(URL(string: address)))
    }

    @Test("Missing URL does not require confirmation")
    func missingURL() {
        #expect(!SessionIdentitySwitch.requiresConfirmation(nil))
    }

    @Test("Confirmation finishes once YouTube exposes a session identity")
    func youTubeIdentityDetected() {
        let youtube = URL(string: "https://www.youtube.com/")
        #expect(SessionIdentitySwitch.hasYouTubeIdentity(youtube, dataSyncId: "mock-user||"))
        #expect(!SessionIdentitySwitch.hasYouTubeIdentity(youtube, dataSyncId: "mock-brand||mock-user"))
        #expect(!SessionIdentitySwitch.hasYouTubeIdentity(youtube, dataSyncId: "||"))
        #expect(!SessionIdentitySwitch.hasYouTubeIdentity(youtube, dataSyncId: ""))
        #expect(!SessionIdentitySwitch.hasYouTubeIdentity(youtube, dataSyncId: nil))
        #expect(!SessionIdentitySwitch.hasYouTubeIdentity(URL(string: "https://accounts.google.com/"), dataSyncId: "mock-user||"))
    }

    @Test("Interactive confirmation checks the selected primary owner")
    func verifyOwner() async throws {
        let client = MockYTMusicClient()
        let owner = AccountScopes.emailAliasID("owner@example.test")
        let primary = MockUserAccountData.primaryAccount
        let confirmation = try #require(PrimaryAccountConfirmation(owner: owner, primary: primary, allowGuest: false) { client })
        client.accountsListResponse = AccountsListResponse(googleEmail: "another@example.test", accounts: [primary])
        await #expect(throws: SessionSwitchError.self) { try await confirmation.verify() }
        var mixed = AccountsListResponse(googleEmail: "owner@example.test", accounts: [primary])
        mixed.primaryOwnerEmail = "another@example.test"
        client.accountsListResponse = mixed
        await #expect(throws: SessionSwitchError.self) { try await confirmation.verify() }
        let other = UserAccount.from(name: "Other", handle: nil, brandId: nil, thumbnailURL: nil, isSelected: false)
        client.accountsListResponse = AccountsListResponse(googleEmail: "owner@example.test", accounts: [other, primary])
        await #expect(throws: SessionSwitchError.self) { try await confirmation.verify() }
        client.accountsListResponse = AccountsListResponse(googleEmail: "owner@example.test", accounts: [primary])
        try await confirmation.verify()
    }

    @Test("Restoration and recovery cannot open interactive confirmation")
    func backgroundNavigation() async throws {
        let webKit = MockWebKitManager()
        let navigator = SessionNavigator(webKitManager: webKit)
        let url = try #require(URL(string: "https://www.youtube.com/signin"))
        let primary = UserAccount.from(name: "Test", handle: nil, brandId: nil, thumbnailURL: nil, isSelected: false, signinURL: url)
        let confirmation = try #require(PrimaryAccountConfirmation(owner: "mock-owner", primary: primary, allowGuest: false) { MockYTMusicClient() })
        try await navigator.navigate(to: url, brandId: nil)
        try await navigator.switchIdentity(to: primary, confirmation: confirmation)
        #expect(await navigator.attempt(primary))
        #expect(webKit.confirmationAllowed == [false, true, false])
    }
}
