import Foundation
import Testing
@testable import Kaset

@Suite("Local data ownership", .serialized, .tags(.service))
@MainActor
struct LocalDataOwnershipTests {
    private static let pin = SidebarPinnedItem.from(TestFixtures.makePlaylist(id: "VLPL-private"))
    private let pins = SidebarPinnedItemsManager.shared
    private let searches = YouTubeSearchHistoryStore.shared

    @Test("Another Google user on this Mac sees neither pins nor searches", arguments: [false, true])
    func nextUser(signsOut: Bool) async throws {
        try await ChannelResolutionTests.withServices { services in
            services.respond(as: "first@example.test")
            await services.resolve()
            self.pins.add(Self.pin)
            try self.searches.record(#require(YouTubeSearchQuery("private")))
            #expect(self.pins.isPinned(Self.pin) && self.searches.entries.map(\.text) == ["private"])
            defer { self.searches.clear() }

            if signsOut {
                #expect(await services.auth.signOut())
            } else {
                services.auth.sessionExpired()
            }
            #expect(self.pins.items.isEmpty && self.searches.entries.isEmpty)
            services.respond(as: "second@example.test")
            services.auth.completeLogin(sapisid: "mock-second")
            try #require(await eventually { services.auth.canWrite })
            #expect(self.pins.items.isEmpty && self.searches.entries.isEmpty)

            services.auth.sessionExpired()
            services.respond(as: "first@example.test")
            services.auth.completeLogin(sapisid: "mock-third")
            try #require(await eventually { services.auth.canWrite })
            #expect(self.searches.entries.map(\.text) == ["private"])
        }
    }

    @Test("A known user keeps their searches when the account list is unavailable at launch")
    func offlineLaunch() async throws {
        let suite = "LocalDataOwnership.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let retry = RetrySchedule(initialDelay: .seconds(600))
        let online = await ChannelResolutionTests.Services(retry: retry, defaults: defaults)
        online.respond(as: "first@example.test")
        await online.resolve()
        try self.searches.record(#require(YouTubeSearchQuery("private")))
        defer {
            self.searches.clear()
            online.harness.tearDown()
        }

        let offline = await ChannelResolutionTests.Services(retry: retry, defaults: defaults)
        offline.harness.client.shouldThrowError = URLError(.notConnectedToInternet)
        await offline.accounts.fetchAccounts()
        #expect(!offline.auth.canWrite)
        #expect(self.searches.entries.map(\.text) == ["private"])

        let stranger = await ChannelResolutionTests.Services(retry: retry, sapisid: "mock-stranger", defaults: defaults)
        #expect(self.searches.entries.isEmpty)
        #expect(!stranger.auth.canWrite)
        await offline.auth.checkLoginStatus()
        offline.harness.client.shouldThrowError = nil
        offline.respond(as: "first@example.test")
        await offline.accounts.fetchAccounts()
        #expect(self.searches.entries.map(\.text) == ["private"])
    }

    @Test("Unowned data goes only to a user this Mac already knew, and to a guest only if nobody ever signed in")
    func unownedDataEligibility() throws {
        let suite = "LocalDataOwnership.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let recorded = UnownedLocalData.recorded(in: defaults, ownerIDs: ["first"], hadLogin: true)
        #expect(recorded.belongsToUser("first") && !recorded.belongsToUser("second") && !recorded.belongsToGuest)
        #expect(UnownedLocalData.recorded(in: defaults, ownerIDs: ["first", "second"], hadLogin: true) == recorded)

        let fresh = UnownedLocalData()
        #expect(fresh.belongsToUser("anyone") && fresh.belongsToGuest)
        #expect(!UnownedLocalData(hadLogin: true).belongsToGuest)
    }
}
