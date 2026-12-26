import Foundation
import Testing
@testable import Kaset

@Suite(.tags(.service))
@MainActor
struct SidebarPinnedItemsManagerTests {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("SidebarPins-\(UUID().uuidString)")

    private func manager(_ owner: LocalDataOwner, adoptsUnowned: Bool = false) -> SidebarPinnedItemsManager {
        let manager = SidebarPinnedItemsManager(directory: self.directory)
        manager.activate(owner, adoptsUnowned: adoptsUnowned)
        return manager
    }

    private func playlist(_ id: PlaylistID) -> SidebarPinnedItem {
        .from(TestFixtures.makePlaylist(id: id))
    }

    @Test("Pins are added once, persisted, and toggled by playlist identity")
    func addPersistToggle() {
        let manager = self.manager(.channel("first"))
        manager.add(self.playlist("VLPL1"))
        manager.add(.from(TestFixtures.makeAlbum(id: "MPRE-a")))
        manager.add(self.playlist("PL1"))
        #expect(manager.items.map(\.contentId) == ["PL1", "MPRE-a"])
        #expect(manager.isPinned(self.playlist("PL1")))
        #expect(self.manager(.channel("first")).items.count == 2)

        manager.toggle(self.playlist("PL1"))
        #expect(manager.items.map(\.contentId) == ["MPRE-a"])
    }

    @Test("Removed playlist pins restore at their original positions")
    func removeAndRestore() {
        let manager = SidebarPinnedItemsManager(directory: nil)
        manager.reset(with: [self.playlist("VLPL1"), self.playlist("VLPL2"), self.playlist("VLPL3")])
        let removed = manager.removePlaylistPins(matching: "PL2")
        #expect(manager.items.map(\.contentId) == ["PL1", "PL3"])
        manager.restore(removed)
        #expect(manager.items.map(\.contentId) == ["PL1", "PL2", "PL3"])
    }

    @Test("Pins can be reordered")
    func reorder() {
        let manager = SidebarPinnedItemsManager(directory: nil)
        manager.reset(with: [self.playlist("A"), self.playlist("B"), self.playlist("C")])
        manager.moveDown(contentId: "A")
        #expect(manager.items.map(\.contentId) == ["B", "A", "C"])
        manager.moveUp(contentId: "C")
        manager.moveToTop(contentId: "C")
        manager.moveToEnd(contentId: "B")
        #expect(manager.items.map(\.contentId) == ["C", "A", "B"])
    }

    @Test("Pins of one owner are never shown to another")
    func pinsStayWithTheirOwner() {
        let manager = self.manager(.channel("first"))
        manager.add(self.playlist("VLPL1"))
        for other in [LocalDataOwner.unknown, .guest, .channel("second")] {
            manager.activate(other, adoptsUnowned: false)
            #expect(manager.items.isEmpty)
        }
        manager.add(self.playlist("VLPL2"))
        manager.activate(.channel("first"), adoptsUnowned: false)
        #expect(manager.items.map(\.contentId) == ["PL1"])
    }

    @Test("Another channel's pinned page is left when that channel has not pinned it")
    func pinnedPageOfAnotherOwner() {
        let manager = self.manager(.channel("first"))
        manager.add(self.playlist("PL1"))
        let route = MusicRoute.pinned(self.playlist("PL1"))
        #expect(route.available(in: manager) == route)
        manager.activate(.channel("second"), adoptsUnowned: false)
        #expect(route.available(in: manager) == .item(.home))
        #expect(MusicRoute.item(.library).available(in: manager) == .item(.library))
    }

    @Test("Pins cannot be edited while their owner is unknown")
    func unknownOwnerIsReadOnly() {
        let manager = self.manager(.unknown)
        manager.add(self.playlist("VLPL1"))
        #expect(manager.items.isEmpty)
    }

    @Test("Pins removed for a failed deletion return to their owner after the session expires")
    func restoreAfterExpiry() {
        let manager = self.manager(.channel("first"))
        manager.add(self.playlist("VLPL1"))
        let removed = manager.removePlaylistPins(matching: "PL1")
        manager.activate(.unknown, adoptsUnowned: false)
        manager.restore(removed)
        #expect(manager.items.isEmpty)
        #expect(self.manager(.channel("first")).items.map(\.contentId) == ["PL1"])
    }

    @Test("Pins saved by an older version go to one owner, once, and keep their order")
    func adoptOlderPins() throws {
        let older = self.directory.appendingPathComponent("sidebar-pins.json")
        try FileManager.default.createDirectory(at: self.directory, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: #require(Bundle.module.url(forResource: "sidebar_pins_unowned", withExtension: "json")), to: older)

        #expect(self.manager(.channel("ineligible")).items.isEmpty)
        #expect(FileManager.default.fileExists(atPath: older.path))

        let first = self.manager(.channel("first"), adoptsUnowned: true)
        #expect(first.items.map(\.contentId) == ["PL1", "PL2", "MPREb_album"])
        #expect(first.items.map(\.title) == ["Evening Mix", "Road Trip", "First Album"])
        #expect(first.items.map(\.subtitle) == ["Someone", "Owner", "Artist"])
        first.remove(contentId: "PL1")
        #expect(self.manager(.channel("second"), adoptsUnowned: true).items.isEmpty)
        #expect(self.manager(.channel("first"), adoptsUnowned: true).items.map(\.contentId) == ["PL2", "MPREb_album"])
    }

    @Test("Unreadable pins are kept on disk instead of being overwritten")
    func unreadablePins() throws {
        let file = self.directory.appendingPathComponent("sidebar-pins-first.json")
        try FileManager.default.createDirectory(at: self.directory, withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: file)
        self.manager(.channel("first")).add(self.playlist("VLPL1"))
        #expect(try Data(contentsOf: file) == Data("not json".utf8))
    }

    @Test("One-track albums are labelled as singles")
    func singles() {
        let single = Album(id: "MPRE-s", title: "One track, unknown kind", artists: [], thumbnailURL: nil, year: nil, trackCount: 1)
        #expect(SidebarPinnedItem.from(single).typeLabel == "Album")
        for (kind, label) in [(Album.Kind.album, "Album"), (.single, "Single"), (.ep, "EP"), (.audiobook, "Audiobook")] {
            let release = Album(id: "MPRE-r", title: "Release", artists: [], thumbnailURL: nil, year: nil, trackCount: 5, kind: kind)
            #expect(SidebarPinnedItem.from(release).typeLabel == String(localized: String.LocalizationValue(label)))
            #expect(FavoriteItem.from(release).typeLabel == SidebarPinnedItem.from(release).typeLabel)
        }
        #expect(SidebarPinnedItem.from(TestFixtures.makeAlbum()).typeLabel == "Album")
    }
}
