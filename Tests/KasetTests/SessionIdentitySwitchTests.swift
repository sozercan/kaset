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
        #expect(SessionIdentitySwitch.hasYouTubeIdentity(youtube, dataSyncId: "mock-brand||mock-user"))
        #expect(!SessionIdentitySwitch.hasYouTubeIdentity(youtube, dataSyncId: ""))
        #expect(!SessionIdentitySwitch.hasYouTubeIdentity(youtube, dataSyncId: nil))
        #expect(!SessionIdentitySwitch.hasYouTubeIdentity(URL(string: "https://accounts.google.com/"), dataSyncId: "mock-user||"))
    }
}
