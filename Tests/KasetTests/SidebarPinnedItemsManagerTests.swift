import Foundation
import Testing
@testable import Kaset

@Suite(.tags(.service))
@MainActor
struct SidebarPinnedItemsManagerTests {
    let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("SidebarPins-\(UUID().uuidString).json")

    private func playlist(_ id: String) -> SidebarPinnedItem {
        .from(TestFixtures.makePlaylist(id: id))
    }

    @Test("Pins are added once, persisted, and toggled by playlist identity")
    func addPersistToggle() {
        defer { try? FileManager.default.removeItem(at: self.fileURL) }
        let manager = SidebarPinnedItemsManager(fileURL: self.fileURL)
        manager.add(self.playlist("VLPL1"))
        manager.add(.from(TestFixtures.makeAlbum(id: "MPRE-a")))
        manager.add(self.playlist("PL1"))
        #expect(manager.items.map(\.contentId) == ["VLPL1", "MPRE-a"])
        #expect(manager.isPinned(self.playlist("PL1")))
        #expect(SidebarPinnedItemsManager(fileURL: self.fileURL).items.count == 2)

        manager.toggle(self.playlist("PL1"))
        #expect(manager.items.map(\.contentId) == ["MPRE-a"])
    }

    @Test("Removed playlist pins restore at their original positions")
    func removeAndRestore() {
        let manager = SidebarPinnedItemsManager(fileURL: nil)
        manager.reset(with: [self.playlist("VLPL1"), self.playlist("VLPL2"), self.playlist("VLPL3")])
        let removed = manager.removePlaylistPins(matching: "PL2")
        #expect(manager.items.map(\.contentId) == ["VLPL1", "VLPL3"])
        manager.restore(removed)
        #expect(manager.items.map(\.contentId) == ["VLPL1", "VLPL2", "VLPL3"])
    }

    @Test("Restoring skips a playlist that was pinned again under its other ID")
    func restoreSkipsEquivalentPin() {
        let manager = SidebarPinnedItemsManager(fileURL: nil)
        manager.reset(with: [self.playlist("VLPL1")])
        let removed = manager.removePlaylistPins(matching: "PL1")
        manager.add(self.playlist("PL1"))
        manager.restore(removed)
        #expect(manager.items.map(\.contentId) == ["PL1"])
    }

    @Test("Pins can be reordered")
    func reorder() {
        let manager = SidebarPinnedItemsManager(fileURL: nil)
        manager.reset(with: [self.playlist("A"), self.playlist("B"), self.playlist("C")])
        manager.moveDown(contentId: "A")
        #expect(manager.items.map(\.contentId) == ["B", "A", "C"])
        manager.moveUp(contentId: "C")
        manager.moveToTop(contentId: "C")
        manager.moveToEnd(contentId: "B")
        #expect(manager.items.map(\.contentId) == ["C", "A", "B"])
    }

    @Test("One-track albums are labelled as singles")
    func singles() {
        let single = Album(id: "MPRE-s", title: "Single", artists: [], thumbnailURL: nil, year: nil, trackCount: 1)
        #expect(SidebarPinnedItem.from(single).typeLabel == "Single")
        #expect(SidebarPinnedItem.from(TestFixtures.makeAlbum()).typeLabel == "Album")
    }
}
