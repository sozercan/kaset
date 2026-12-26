import Foundation
import Testing
@testable import Kaset

@Suite(.serialized, .tags(.service))
@MainActor
final class AccountScopesTests {
    struct LegacyOwnerState: Codable, Equatable {
        struct Finalization: Codable, Equatable {
            let sourceOwnerID: String
            let targetOwnerID: String
            let accountIDs: [String]
        }

        var ownerIDsByAliasID: [String: String]
        var accountIDsByOwnerID: [String: [String]]
        var emailAliasIDs: [String]
        var pendingFinalizations: [Finalization]
    }

    private static let sapisid = "test-cookie"
    private static let authAlias = FavoritesManager.opaqueIdentityID(for: "credential\u{1F}test-cookie")
    private static let emailAlias = FavoritesManager.identityID(for: "email\u{1F}owner@example.test")
    private static let otherEmailAlias = FavoritesManager.identityID(for: "email\u{1F}first@example.test")
    private static let accountID = MockUserAccountData.primaryAccount.id

    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("AccountScopesTests-\(UUID().uuidString)")
    let suiteName = "AccountScopesTests-\(UUID().uuidString)"
    let defaults: UserDefaults
    let favorites: FavoritesManager

    init() throws {
        self.defaults = try #require(UserDefaults(suiteName: self.suiteName))
        self.favorites = FavoritesManager(storageDirectory: self.directory)
    }

    deinit {
        UserDefaults().removePersistentDomain(forName: self.suiteName)
        try? FileManager.default.removeItem(at: self.directory)
    }

    @Test func legacyBackupStateRestoresOwnerMapping() throws {
        let legacy = Self.state([Self.authAlias: "owner-a", Self.emailAlias: "owner-a"], owners: ["owner-a"], emails: [Self.emailAlias])
        let data = try JSONEncoder().encode(legacy)
        #expect(self.favorites.saveOwnerStateBackup(data))

        var scopes = self.makeScopes()
        #expect(self.defaults.data(forKey: AccountScopes.defaultsKey) == data)
        scopes.update(from: Self.response(), sapisid: Self.sapisid)

        #expect(scopes.favoritesScopeID(for: Self.accountID) == Self.scope("owner-a"))
        #expect(try self.persisted() == legacy)
        #expect(try self.backup() == legacy)
    }

    @Test func legacyDefaultsStateWithoutOptionalKeysReplacesCorruptBackup() throws {
        let data = Data(#"{"ownerIDsByAliasID":{"\#(Self.authAlias)":"owner-b"},"accountIDsByOwnerID":{"owner-b":["\#(Self.accountID)"]}}"#.utf8)
        #expect(self.favorites.saveOwnerStateBackup(Data("not-json".utf8)))
        self.defaults.set(data, forKey: AccountScopes.defaultsKey)

        var scopes = self.makeScopes()
        #expect(self.favorites.loadOwnerStateBackup() == data)
        scopes.update(from: Self.response(), sapisid: Self.sapisid)

        #expect(scopes.favoritesScopeID(for: Self.accountID) == Self.scope("owner-b"))
        let expected = Self.state([Self.authAlias: "owner-b", Self.emailAlias: "owner-b"], owners: ["owner-b"], emails: [Self.emailAlias])
        #expect(try self.persisted() == expected)
        #expect(try self.backup() == expected)
    }

    @Test func interruptedFinalizationResumesAtInit() throws {
        try self.writeFavorites(["a"], owner: "owner-old")
        try self.writeFavorites(["b", "a"], owner: "owner-a")
        try self.writeFavorites(["c"], owner: "owner-stuck")
        try self.writeRaw(Data("broken".utf8), owner: "owner-missing")
        var legacy = Self.state([Self.authAlias: "owner-a", Self.emailAlias: "owner-a"], owners: ["owner-a"], emails: [Self.emailAlias])
        legacy.pendingFinalizations = [
            .init(sourceOwnerID: "owner-old", targetOwnerID: "owner-a", accountIDs: [Self.accountID]),
            .init(sourceOwnerID: "owner-stuck", targetOwnerID: "owner-missing", accountIDs: [Self.accountID]),
        ]
        try self.defaults.set(JSONEncoder().encode(legacy), forKey: AccountScopes.defaultsKey)

        _ = self.makeScopes()

        #expect(!self.hasFavorites(owner: "owner-old"))
        #expect(try self.favoriteIDs(owner: "owner-a") == ["b", "a"])
        #expect(try self.favoriteIDs(owner: "owner-stuck") == ["c"])
        #expect(try self.persisted().pendingFinalizations == [legacy.pendingFinalizations[1]])
    }

    @Test func authOwnerMergesIntoEmailOwner() throws {
        try self.writeFavorites(["a", "shared"], owner: "owner-old")
        try self.writeFavorites(["shared", "b"], owner: "owner-new")
        let legacy = Self.state([Self.authAlias: "owner-old", Self.emailAlias: "owner-new"], owners: ["owner-old", "owner-new"], emails: [Self.emailAlias])
        try self.defaults.set(JSONEncoder().encode(legacy), forKey: AccountScopes.defaultsKey)
        var scopes = self.makeScopes()

        scopes.update(from: Self.response(), sapisid: Self.sapisid)

        #expect(scopes.favoritesScopeID(for: Self.accountID) == Self.scope("owner-new"))
        #expect(try self.favoriteIDs(owner: "owner-new") == ["shared", "b", "a"])
        #expect(!self.hasFavorites(owner: "owner-old"))
        let expected = Self.state([Self.authAlias: "owner-new", Self.emailAlias: "owner-new"], owners: ["owner-new"], emails: [Self.emailAlias])
        #expect(try self.persisted() == expected)
    }

    @Test func unreadableSourceLeavesMergeUncommitted() throws {
        try self.writeRaw(Data("broken".utf8), owner: "owner-old")
        try self.writeFavorites(["b"], owner: "owner-new")
        let legacy = Self.state([Self.authAlias: "owner-old", Self.emailAlias: "owner-new"], owners: ["owner-old", "owner-new"], emails: [Self.emailAlias])
        try self.defaults.set(JSONEncoder().encode(legacy), forKey: AccountScopes.defaultsKey)
        var scopes = self.makeScopes()

        scopes.update(from: Self.response(), sapisid: Self.sapisid)

        #expect(scopes.favoritesScopeID(for: Self.accountID) == nil)
        #expect(try self.favoriteIDs(owner: "owner-new") == ["b"])
        #expect(try self.persisted() == legacy)
    }

    @Test func conflictingIdentitiesStayUnresolved() throws {
        try self.writeFavorites(["a"], owner: "owner-a")
        try self.writeFavorites(["b"], owner: "owner-b")
        let aliases = [Self.authAlias: "owner-a", Self.otherEmailAlias: "owner-a", Self.emailAlias: "owner-b"]
        let legacy = Self.state(aliases, owners: ["owner-a", "owner-b"], emails: [Self.otherEmailAlias, Self.emailAlias])
        try self.defaults.set(JSONEncoder().encode(legacy), forKey: AccountScopes.defaultsKey)
        var scopes = self.makeScopes()
        let response = Self.response()

        scopes.update(from: response, sapisid: Self.sapisid)

        #expect(scopes.favoritesScopeID(for: Self.accountID) == nil)
        #expect(scopes.contentScopeID(for: Self.accountID) != nil)
        #expect(scopes.requiresBoundary(response: response, sapisid: Self.sapisid, currentAccountID: Self.accountID, nextAccountID: Self.accountID))
        #expect(try self.favoriteIDs(owner: "owner-a") == ["a"])
        #expect(try self.favoriteIDs(owner: "owner-b") == ["b"])
        #expect(try self.persisted() == legacy)
    }

    @Test func persistFailureLeavesScopeUnresolved() throws {
        try FileManager.default.createDirectory(at: self.directory, withIntermediateDirectories: true)
        let blocker = self.directory.appendingPathComponent("blocker")
        try Data().write(to: blocker)
        let legacy = Self.state([Self.authAlias: "owner-a", Self.emailAlias: "owner-a"], owners: ["owner-a"], emails: [Self.emailAlias])
        let data = try JSONEncoder().encode(legacy)
        self.defaults.set(data, forKey: AccountScopes.defaultsKey)
        var scopes = AccountScopes(defaults: self.defaults, favorites: FavoritesManager(storageDirectory: blocker.appendingPathComponent("favorites")))

        scopes.update(from: Self.response(email: "new@example.test"), sapisid: Self.sapisid)

        #expect(scopes.favoritesScopeID(for: Self.accountID) == nil)
        #expect(scopes.contentScopeID(for: Self.accountID) != nil)
        #expect(self.defaults.data(forKey: AccountScopes.defaultsKey) == data)
    }

    private func makeScopes() -> AccountScopes {
        AccountScopes(defaults: self.defaults, favorites: self.favorites)
    }

    private func persisted() throws -> LegacyOwnerState {
        try JSONDecoder().decode(LegacyOwnerState.self, from: #require(self.defaults.data(forKey: AccountScopes.defaultsKey)))
    }

    private func backup() throws -> LegacyOwnerState {
        try JSONDecoder().decode(LegacyOwnerState.self, from: #require(self.favorites.loadOwnerStateBackup()))
    }

    private func writeFavorites(_ ids: [String], owner: String) throws {
        try self.writeRaw(JSONEncoder().encode(ids.map { FavoriteItem.from(TestFixtures.makeSong(id: $0)) }), owner: owner)
    }

    private func writeRaw(_ data: Data, owner: String) throws {
        try FileManager.default.createDirectory(at: self.directory, withIntermediateDirectories: true)
        try data.write(to: self.fileURL(owner: owner))
    }

    private func hasFavorites(owner: String) -> Bool {
        FileManager.default.fileExists(atPath: self.fileURL(owner: owner).path)
    }

    private func favoriteIDs(owner: String) throws -> [String] {
        try JSONDecoder().decode([FavoriteItem].self, from: Data(contentsOf: self.fileURL(owner: owner))).map(\.contentId)
    }

    private func fileURL(owner: String) -> URL {
        self.directory.appendingPathComponent("favorites-\(Self.scope(owner)).json")
    }

    private static func scope(_ owner: String) -> String {
        FavoritesManager.accountScopeID(ownerID: owner, accountID: self.accountID)
    }

    private static func state(_ aliases: [String: String], owners: [String], emails: [String]) -> LegacyOwnerState {
        LegacyOwnerState(
            ownerIDsByAliasID: aliases,
            accountIDsByOwnerID: Dictionary(uniqueKeysWithValues: owners.map { ($0, [self.accountID]) }),
            emailAliasIDs: emails.sorted(),
            pendingFinalizations: []
        )
    }

    private static func response(email: String = "owner@example.test") -> AccountsListResponse {
        AccountsListResponse(googleEmail: email, accounts: [MockUserAccountData.primaryAccount], selectedAccountID: "primary")
    }
}
