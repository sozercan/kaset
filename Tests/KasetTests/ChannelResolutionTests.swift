import Foundation
import Testing
@testable import Kaset

@Suite("Channel resolution", .serialized, .tags(.service))
@MainActor
struct ChannelResolutionTests {
    @MainActor
    struct Services {
        let harness = PlayerHarness()
        let auth: AuthService
        let accounts: AccountService
        let video: YouTubePlayerService

        init(retry: RetrySchedule, sapisid: String = "mock-first", defaults: UserDefaults? = nil) async {
            let webKit = MockWebKitManager()
            webKit.sapisidValue = sapisid
            self.auth = AuthService(webKitManager: webKit)
            self.accounts = AccountService(
                ytMusicClient: self.harness.client, authService: self.auth, webKitManager: webKit,
                favoritesOwnerDefaults: defaults, retry: retry
            )
            self.video = YouTubePlayerService(playbackController: MockYouTubeWatchPlaybackController())
            AppServices.bindPlayback(auth: self.auth, accounts: self.accounts, player: self.harness.player, youtubePlayer: self.video)
            await self.auth.checkLoginStatus()
        }

        func respond(as email: String?, accounts: [UserAccount] = [MockUserAccountData.primaryAccount]) {
            self.harness.client.accountsListResponse = AccountsListResponse(googleEmail: email, accounts: accounts, selectedAccountID: "primary")
        }

        func resolve() async {
            await self.accounts.fetchAccounts()
            await self.accounts.waitForSessionPin()
        }
    }

    static func withServices(retry: RetrySchedule? = nil, perform: (Services) async throws -> Void) async throws {
        let saved = UserDefaults.standard.string(forKey: "selectedBrandId")
        UserDefaults.standard.removeObject(forKey: "selectedBrandId")
        let services = await Services(retry: retry ?? RetrySchedule(initialDelay: .seconds(600), maximumDelay: .seconds(600)))
        defer {
            UserDefaults.standard.set(saved, forKey: "selectedBrandId")
            services.harness.tearDown()
        }
        try await perform(services)
    }

    @Test("A failed account list recovers by itself without repeating the failure")
    func failedListRecovers() async throws {
        try await Self.withServices(retry: RetrySchedule(initialDelay: .milliseconds(20), maximumDelay: .milliseconds(20))) { services in
            services.respond(as: "first@example.test")
            services.harness.client.shouldThrowError = URLError(.timedOut)
            await services.accounts.fetchAccounts()
            guard case .failed = services.auth.principal else {
                Issue.record("Expected a failed lookup")
                return
            }
            #expect(!services.auth.canWrite)
            let failure = try #require(services.accounts.errorSequence)
            let attempts = services.harness.client.fetchAccountsListCallCount
            try #require(await eventually { services.harness.client.fetchAccountsListCallCount > attempts })
            #expect(services.accounts.errorSequence == failure)
            services.harness.client.shouldThrowError = nil
            try #require(await eventually { services.auth.canWrite })
            #expect(services.auth.principal.channel?.isPrimary == true)
        }
    }

    @Test("A failed account list recovers when the user retries")
    func failedListRetriedByUser() async throws {
        try await Self.withServices { services in
            services.respond(as: "first@example.test")
            services.harness.client.shouldThrowError = URLError(.timedOut)
            await services.accounts.fetchAccounts()
            #expect(!services.auth.canWrite)
            services.harness.client.shouldThrowError = nil
            await services.accounts.fetchAccounts()
            #expect(services.auth.canWrite)
        }
    }

    @Test("A failed refresh keeps the channel that was already selected")
    func failedRefreshKeepsChannel() async throws {
        try await Self.withServices { services in
            services.respond(as: "first@example.test")
            await services.resolve()
            let principal = services.auth.principal
            services.harness.client.shouldThrowError = URLError(.timedOut)
            await services.accounts.fetchAccounts()
            #expect(services.auth.principal == principal && services.auth.canWrite)
        }
    }

    enum NextLogin: CaseIterable {
        case sameUser, otherUser, unidentified
    }

    @Test("Only the same Google user gets their queue back after the session expires", arguments: NextLogin.allCases)
    func queueAfterExpiry(login: NextLogin) async throws {
        try await Self.withServices { services in
            let player = services.harness.player
            services.respond(as: "first@example.test")
            await services.resolve()
            await player.playQueue(PlayerHarness.songs("a", "b"), startingAt: 0)
            services.harness.confirm(progress: 12)
            services.video.play(video: .init(MockYouTubeClient.makeVideo(videoId: "v")))
            services.auth.sessionExpired()
            #expect(player.queue.map(\.videoId) == ["a", "b"])

            services.respond(as: ["sameUser": "first@example.test", "otherUser": "second@example.test"]["\(login)"])
            services.auth.completeLogin(sapisid: "mock-second")
            try #require(await eventually { services.auth.canWrite })
            await services.accounts.waitForSessionPin()
            let kept = login == .sameUser
            #expect(player.queue.map(\.videoId) == (kept ? ["a", "b"] : []))
            #expect((services.video.currentVideo != nil) == kept)
            player.session.save()
            let relaunched = services.harness.restored()
            #expect(relaunched.session.restore() == kept)
        }
    }

    @Test("A queue saved before its user was known is not handed to the next login")
    func queueFromUnresolvedLogin() async throws {
        try await Self.withServices { services in
            let player = services.harness.player
            services.harness.client.shouldThrowError = URLError(.timedOut)
            await player.playQueue(PlayerHarness.songs("a"), startingAt: 0)
            #expect(player.session.owner == .signedIn || player.session.owner == nil)
            player.session.save()
            services.auth.sessionExpired()
            services.harness.client.shouldThrowError = nil
            services.respond(as: "second@example.test")
            services.auth.completeLogin(sapisid: "mock-second")
            try #require(await eventually { services.auth.canWrite })
            #expect(player.queue.isEmpty && player.currentTrack == nil)
        }
    }

    @Test("A queue saved by an older version goes to the first user who is identified", arguments: ["authenticated", nil])
    func olderQueue(ownerScope: String?) async throws {
        try await Self.withServices { services in
            let writer = services.harness.player
            await writer.playQueue(PlayerHarness.songs("a", "b"), startingAt: 1)
            writer.session.save()
            let key = "kaset.saved.playbackSession"
            var saved = try JSON(data: #require(services.harness.defaults.data(forKey: key))).object
            saved["ownerScope"] = ownerScope.map(JSON.string)
            let older = try JSON.object(saved).data()

            let sameUser = services.harness.restored()
            services.harness.defaults.set(older, forKey: key)
            #expect(sameUser.session.restore())
            #expect(sameUser.queue.map(\.videoId) == ["a", "b"] && sameUser.currentTrack?.videoId == "b")
            #expect(sameUser.session.claim(for: "first"))
            #expect(sameUser.session.owner == .user("first"))
            await sameUser.session.waitForPendingSave()

            #expect(!sameUser.session.claim(for: "second"))
            #expect(sameUser.queue.isEmpty)
        }
    }

    @Test("Primary channels of different Google users never share a scope")
    func primaryScopes() async throws {
        try await Self.withServices { services in
            services.respond(as: "first@example.test")
            await services.resolve()
            let first = try #require(services.auth.principal.channel)
            services.auth.sessionExpired()
            services.respond(as: "second@example.test")
            services.auth.completeLogin(sapisid: "mock-second")
            try #require(await eventually { services.auth.canWrite })
            let second = try #require(services.auth.principal.channel)
            #expect(first.id == second.id && first.scopeID != second.scopeID && first.ownerID != second.ownerID)
            #expect(SongLikeStatusManager.shared.activeAccountID == second.scopeID)
        }
    }

    @Test("Music started by the next login before it is identified stays with that login")
    func queueStartedByNextLogin() async throws {
        try await Self.withServices { services in
            let player = services.harness.player
            services.respond(as: "first@example.test")
            await services.resolve()
            await player.playQueue(PlayerHarness.songs("a", "b"), startingAt: 0)
            services.auth.sessionExpired()

            services.harness.client.shouldThrowError = URLError(.timedOut)
            services.auth.completeLogin(sapisid: "mock-second")
            try #require(await eventually { services.accounts.accountResolutionFailed })
            await player.playQueue(PlayerHarness.songs("c"), startingAt: 0)
            player.session.save()
            #expect(player.session.owner == .signedIn)

            services.harness.client.shouldThrowError = nil
            services.respond(as: "second@example.test")
            await services.accounts.fetchAccounts()
            #expect(player.queue.map(\.videoId) == ["c"])
            #expect(try player.session.owner == .user(#require(services.auth.principal.channel?.ownerID)))
        }
    }

    @Test("A login that turns out to be another Google user does not keep the first one's queue or scope")
    func userChangesWithinLogin() async throws {
        try await Self.withServices { services in
            let player = services.harness.player
            services.respond(as: "first@example.test")
            await services.resolve()
            let first = try #require(services.auth.principal.channel)
            await player.playQueue(PlayerHarness.songs("a"), startingAt: 0)

            for email in ["second@example.test", nil] {
                services.respond(as: email)
                await services.accounts.fetchAccounts()
                let next = try #require(services.auth.principal.channel)
                #expect(player.queue.isEmpty)
                #expect(next.scopeID != first.scopeID && next.ownerID != first.ownerID)
            }
        }
    }

    @Test("A saved queue is claimed even while Music is turned off")
    func claimWithoutRestoring() async throws {
        try await Self.withServices { services in
            let writer = services.harness.player
            await writer.playQueue(PlayerHarness.songs("a"), startingAt: 0)
            writer.session.save(owner: .signedIn)

            let videoOnly = services.harness.restored()
            videoOnly.session.loadOwnerScopeWithoutRestoring()
            #expect(videoOnly.session.claim(for: "first"))

            let relaunched = services.harness.restored()
            #expect(relaunched.session.restore())
            #expect(relaunched.session.owner == .user("first"))
            #expect(!relaunched.session.claim(for: "second"))
            #expect(relaunched.queue.isEmpty)
        }
    }
}
