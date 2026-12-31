import AppKit
import Testing
@testable import Kaset

@Suite("Dock menu", .serialized)
@MainActor
struct AppDelegateDockMenuTests {
    init() {
        SongLikeStatusManager.shared.clearCache()
        SongLikeStatusManager.shared.setActiveAccountID(nil)
    }

    private func delegate(signedIn: Bool = true, status: LikeStatus? = nil) -> (AppDelegate, PlayerService) {
        let player = PlayerService()
        if signedIn {
            let auth = AuthService(webKitManager: MockWebKitManager())
            auth.completeLogin(sapisid: "test-sapisid")
            player.setAuthService(auth)
        }
        if let status {
            player.currentTrack = TestFixtures.makeSong(id: "v1")
            player.currentTrackLikeStatus = status
        }
        let delegate = AppDelegate()
        delegate.playerService = player
        return (delegate, player)
    }

    private func likeItem(_ delegate: AppDelegate) -> NSMenuItem? {
        delegate.applicationDockMenu(NSApplication.shared)?.items.first { $0.action == NSSelectorFromString("dockMenuToggleLike") }
    }

    @Test(
        "Like item title and enablement follow the current track and account",
        arguments: [(true, nil), (true, .indifferent), (false, .indifferent), (true, .like)] as [(Bool, LikeStatus?)]
    )
    func likeItemState(signedIn: Bool, status: LikeStatus?) {
        let (delegate, player) = self.delegate(signedIn: signedIn, status: status)
        let item = withExtendedLifetime(player) { self.likeItem(delegate) }
        #expect(item?.title == (signedIn && status == .like ? "Unlike" : "Like"))
        #expect(item?.isEnabled == (signedIn && status != nil))
    }

    @Test("Triggering the Like item toggles the like state", arguments: [(LikeStatus.indifferent, LikeStatus.like), (.like, .indifferent)])
    func togglesLike(from initial: LikeStatus, to expected: LikeStatus) async throws {
        let (delegate, player) = self.delegate(status: initial)
        let item = try #require(self.likeItem(delegate))
        #expect(item.target === delegate)

        _ = try delegate.perform(#require(item.action))

        for _ in 0 ..< 20 where player.currentTrackLikeStatus != expected {
            try? await Task.sleep(for: .milliseconds(50))
        }
        #expect(player.currentTrackLikeStatus == expected)
    }

    @Test("Transport items stay enabled with no current track")
    func transportItemsEnabled() {
        let (delegate, player) = self.delegate()
        let menu = withExtendedLifetime(player) { delegate.applicationDockMenu(NSApplication.shared) }
        for action in ["dockMenuPlayPause", "dockMenuNext", "dockMenuPrevious"] {
            #expect(menu?.items.first { $0.action == NSSelectorFromString(action) }?.isEnabled == true)
        }
    }
}
