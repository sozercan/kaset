import Foundation
import Testing
@testable import Kaset

@Suite("Playback data store", .serialized, .tags(.service))
@MainActor
struct PlaybackDataStoreTests {
    @Test("Both players use the shared cookies only while the browser plays as the selected channel")
    func derivedStore() async {
        let auth = AuthService(webKitManager: MockWebKitManager())
        #expect(auth.playbackDataStore == .cookieFree)
        auth.completeLogin(sapisid: "test-sapisid")
        for selection in [ChannelSelection.unresolved, .failed, .selected(.primary, .unconfirmed)] {
            auth.publish(selection)
            #expect(auth.playbackDataStore == .cookieFree)
        }
        for identity in [BrowserIdentity.reported, .verified] {
            auth.publish(.selected(.primary, identity))
            #expect(auth.playbackDataStore == .shared)
        }
        await auth.enterGuestMode()
        #expect(auth.playbackDataStore == .cookieFree)
        await auth.exitGuestMode()
        #expect(auth.playbackDataStore == .shared)
        auth.startLogin()
        #expect(auth.playbackDataStore == .cookieFree)
        auth.sessionExpired()
        #expect(auth.playbackDataStore == .cookieFree)
    }

    @Test("A video started while the channel is unconfirmed is cookie-free whoever starts it")
    func videoFollowsChannel() {
        let auth = AuthService(webKitManager: MockWebKitManager())
        let controller = MockYouTubeWatchPlaybackController()
        let player = YouTubePlayerService(playbackController: controller)
        player.authService = auth
        auth.signIn(identity: .unconfirmed)
        player.play(video: .init(MockYouTubeClient.makeVideo(videoId: "a")))
        auth.publish(.selected(.primary, .verified))
        player.play(video: .init(MockYouTubeClient.makeVideo(videoId: "b")))
        #expect(controller.cookieFreeStores == [true, false])
    }
}
