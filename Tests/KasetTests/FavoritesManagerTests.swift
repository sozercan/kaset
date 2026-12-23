import Foundation
import Testing
@testable import Kaset

@Suite(.tags(.service))
@MainActor
struct FavoritesManagerTests {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("FavoritesTests-\(UUID().uuidString)")
    let manager: FavoritesManager

    init() {
        self.manager = FavoritesManager(storageDirectory: self.directory)
        self.manager.setActiveAccountScopeID("scope-a")
    }

    private func song(_ id: String) -> FavoriteItem {
        .from(TestFixtures.makeSong(id: id))
    }

    private func write(_ items: [FavoriteItem], to name: String) throws {
        try FileManager.default.createDirectory(at: self.directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(items).write(to: self.directory.appendingPathComponent(name))
    }

    @Test("Items of every kind can be added once, toggled, and removed")
    func addToggleRemove() {
        let items: [FavoriteItem] = [
            self.song("s1"),
            .from(TestFixtures.makeAlbum()),
            .from(TestFixtures.makePlaylist()),
            .from(TestFixtures.makeArtist()),
            .from(TestFixtures.makePodcastShow()),
        ]
        items.forEach(self.manager.add)
        self.manager.add(self.song("s1"))
        #expect(self.manager.items.map(\.contentId) == items.reversed().map(\.contentId))

        self.manager.toggle(self.song("s1"))
        #expect(!self.manager.isPinned(contentId: "s1"))
        self.manager.toggle(self.song("s1"))
        #expect(self.manager.items.first?.contentId == "s1")
        self.manager.remove(contentId: "missing")
        #expect(self.manager.items.count == 5)
    }

    @Test("A playlist is one favorite whichever ID form it was saved with")
    func playlistIDForms() throws {
        self.manager.add(.from(TestFixtures.makePlaylist(id: "VLPLx")))
        self.manager.add(.from(TestFixtures.makePlaylist(id: "PLx")))
        #expect(self.manager.items.count == 1)

        let saved = try #require(String(data: JSONEncoder().encode([
            FavoriteItem.from(TestFixtures.makePlaylist(id: "PLold")), .from(TestFixtures.makePlaylist(id: "PLnew")),
        ]), encoding: .utf8))
        let legacy = saved.replacingOccurrences(of: "PLold", with: "VLPLnew")
        try FileManager.default.createDirectory(at: self.directory, withIntermediateDirectories: true)
        try Data(legacy.utf8).write(to: self.directory.appendingPathComponent("favorites-scope-c.json"))
        self.manager.setActiveAccountScopeID("scope-c")
        #expect(self.manager.items.map(\.contentId) == ["PLnew"])
        #expect(self.manager.isPinned(contentId: "PLnew"))
    }

    @Test("Items can be reordered")
    func reorder() {
        ["a", "b", "c"].map(self.song).forEach(self.manager.add)
        self.manager.moveToEnd(contentId: "c")
        #expect(self.manager.items.map(\.contentId) == ["b", "a", "c"])
        self.manager.moveToTop(contentId: "a")
        #expect(self.manager.items.map(\.contentId) == ["a", "b", "c"])
        self.manager.move(from: [0], to: 2)
        #expect(self.manager.items.map(\.contentId) == ["b", "a", "c"])
    }

    @Test("Favorites persist per scope and are isolated between scopes")
    func scopesPersistAndIsolate() {
        self.manager.add(self.song("a-only"))
        self.manager.setActiveAccountScopeID("scope-b")
        #expect(self.manager.items.isEmpty)
        self.manager.add(self.song("b-only"))

        self.manager.setActiveAccountScopeID(nil)
        #expect(self.manager.items.isEmpty)
        self.manager.add(self.song("ignored"))
        #expect(!self.manager.canMutate)

        let reloaded = FavoritesManager(storageDirectory: self.directory)
        reloaded.setActiveAccountScopeID("scope-a")
        #expect(reloaded.items.map(\.contentId) == ["a-only"])
    }

    @Test("Guest mode defers scope changes and restores the last account scope")
    func guestMode() {
        self.manager.add(self.song("a"))
        self.manager.enterGuestMode()
        #expect(self.manager.items.isEmpty)
        self.manager.setActiveAccountScopeID("scope-b")
        #expect(self.manager.activeScopeID == "guest")

        self.manager.exitGuestMode()
        #expect(self.manager.activeScopeID == "scope-b")
        self.manager.setActiveAccountScopeID("scope-a")
        #expect(self.manager.items.map(\.contentId) == ["a"])
    }

    @Test("Legacy global and account files migrate into the activated scope")
    func legacyMigration() throws {
        try self.write([self.song("global")], to: "favorites.json")
        try self.write([self.song("account")], to: "favorites-acct1.json")
        self.manager.setActiveAccountScopeID("scope-b", legacyAccountID: "acct1")

        #expect(Set(self.manager.items.map(\.contentId)) == ["global", "account"])
        #expect(!FileManager.default.fileExists(atPath: self.directory.appendingPathComponent("favorites.json").path))
    }

    @Test("A legacy claim left by an earlier build merges only into the scope it is bound to")
    func legacyClaimRecovery() throws {
        let sourceID = FavoritesManager.opaqueIdentityID(for: "favorites.json")
        let claimName = ".favorites-legacy-claim-scope-c-\(sourceID).json"
        try self.write([self.song("claimed")], to: claimName)

        self.manager.setActiveAccountScopeID("scope-b")
        #expect(self.manager.items.isEmpty)

        self.manager.setActiveAccountScopeID("scope-c")
        #expect(self.manager.items.map(\.contentId) == ["claimed"])
        #expect(!FileManager.default.fileExists(atPath: self.directory.appendingPathComponent(claimName).path))
    }

    @Test("An unreadable scope file is never overwritten")
    func unreadableScope() throws {
        let scope = "scope-corrupt"
        try FileManager.default.createDirectory(at: self.directory, withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: self.directory.appendingPathComponent("favorites-\(scope).json"))
        self.manager.setActiveAccountScopeID(scope)
        self.manager.add(self.song("x"))

        #expect(!self.manager.canMutate)
        #expect(try String(contentsOf: self.directory.appendingPathComponent("favorites-\(scope).json"), encoding: .utf8) == "not json")
    }

    @Test("Owner merges copy favorites into the target and remove the source only on finalization")
    func ownerMerge() {
        let source = FavoritesManager.accountScopeID(ownerID: "old", accountID: "acct")
        let target = FavoritesManager.accountScopeID(ownerID: "new", accountID: "acct")
        #expect(source != FavoritesManager.accountScopeID(ownerID: "old", accountID: "other"))
        self.manager.setActiveAccountScopeID(target)
        self.manager.add(self.song("target"))
        self.manager.setActiveAccountScopeID(source)
        self.manager.add(self.song("source"))

        #expect(self.manager.prepareAccountScopeMerge(fromOwnerID: "old", intoOwnerID: "new", accountIDs: ["acct"]))
        #expect(self.manager.commitAccountScopeMerge(fromOwnerID: "old", intoOwnerID: "new", accountIDs: ["acct"]))
        #expect(self.manager.items.map(\.contentId) == ["source"])

        #expect(self.manager.finalizeAccountScopeMerge(fromOwnerID: "old", intoOwnerID: "new", accountIDs: ["acct"]))
        #expect(self.manager.activeScopeID == target)
        #expect(self.manager.items.map(\.contentId) == ["target", "source"])
    }

    @Test("Owner-state backups round-trip and identity hashes are stable")
    func backupsAndIdentity() {
        #expect(self.manager.saveOwnerStateBackup(Data("state".utf8)))
        #expect(self.manager.loadOwnerStateBackup() == Data("state".utf8))
        #expect(FavoritesManager.identityID(for: " User@Example.com ") == FavoritesManager.identityID(for: "user@example.com"))
        #expect(FavoritesManager.opaqueIdentityID(for: "Abc") != FavoritesManager.opaqueIdentityID(for: "abc"))
    }

    @Test("FavoriteItem exposes display metadata and compares by content ID")
    func favoriteItemMetadata() {
        let show = FavoriteItem.from(TestFixtures.makePodcastShow(id: "show", title: "Show", author: nil))
        #expect(show.contentId == "show")
        #expect(show.title == "Show")
        #expect(show.subtitle == "Podcast")
        #expect(show.typeLabel == "Podcast")
        #expect(self.song("s") == self.song("s"))
    }
}
