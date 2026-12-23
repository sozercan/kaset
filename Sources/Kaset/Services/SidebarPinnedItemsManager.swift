import Foundation
import Observation

@MainActor
@Observable
final class SidebarPinnedItemsManager {
    struct RemovedPin {
        let item: SidebarPinnedItem
        let index: Int
        let owner: LocalDataOwner
    }

    static let shared = SidebarPinnedItemsManager(
        directory: UITestConfig.isUITestMode || UITestConfig.isRunningUnitTests
            ? nil
            : URL.applicationSupportDirectory.appendingPathComponent("Kaset", isDirectory: true)
    )

    private(set) var items: [SidebarPinnedItem] = []
    private var owner = LocalDataOwner.unknown
    private var isWritable: Bool
    private let directory: URL?

    init(directory: URL?) {
        self.directory = directory
        self.isWritable = directory == nil
    }

    func activate(_ owner: LocalDataOwner, adoptsUnowned: Bool) {
        let adopted = adoptsUnowned && self.adoptUnownedPins(for: owner)
        guard adopted || owner != self.owner else { return }
        self.owner = owner
        let items = try? self.read(owner)
        self.items = items ?? []
        self.isWritable = self.directory == nil || items != nil
    }

    func isPinned(contentId: String) -> Bool {
        self.items.contains { $0.contentId == contentId }
    }

    func isPinned(_ item: SidebarPinnedItem) -> Bool {
        self.items.contains { $0.identity == item.identity }
    }

    func add(_ item: SidebarPinnedItem) {
        guard !self.isPinned(item) else { return }
        self.update { $0.append(item) }
    }

    func toggle(_ item: SidebarPinnedItem) {
        if self.isPinned(item) {
            self.update { $0.removeAll { $0.identity == item.identity } }
        } else {
            self.add(item)
        }
    }

    func remove(contentId: String) {
        self.update { $0.removeAll { $0.contentId == contentId } }
    }

    @discardableResult
    func removePlaylistPins(matching playlistId: String) -> [RemovedPin] {
        let identity = SidebarPinnedItem.playlistIdentity(playlistId)
        let removed = self.items.enumerated()
            .filter { $0.element.identity == identity }
            .map { RemovedPin(item: $0.element, index: $0.offset, owner: self.owner) }
        if !removed.isEmpty {
            self.update { $0.removeAll { $0.identity == identity } }
        }
        return removed
    }

    func restore(_ removedPins: [RemovedPin]) {
        guard let owner = removedPins.first?.owner else { return }
        self.update(owner) { items in
            for pin in removedPins.sorted(by: { $0.index < $1.index }) where !items.contains(where: { $0.identity == pin.item.identity }) {
                items.insert(pin.item, at: min(pin.index, items.endIndex))
            }
        }
    }

    func move(from source: IndexSet, to destination: Int) {
        self.update { $0.move(fromOffsets: source, toOffset: destination) }
    }

    func moveUp(contentId: String) {
        self.move(contentId: contentId) { max($0 - 1, 0) }
    }

    func moveDown(contentId: String) {
        self.move(contentId: contentId) { $0 + 2 }
    }

    func moveToTop(contentId: String) {
        self.move(contentId: contentId) { _ in 0 }
    }

    func moveToEnd(contentId: String) {
        self.move(contentId: contentId) { _ in self.items.count }
    }

    func reset(with items: [SidebarPinnedItem]) {
        self.update { $0 = items }
    }

    private func move(contentId: String, to destination: (Int) -> Int) {
        guard let index = self.items.firstIndex(where: { $0.contentId == contentId }) else { return }
        self.move(from: [index], to: min(destination(index), self.items.count))
    }

    private func update(_ target: LocalDataOwner? = nil, _ change: (inout [SidebarPinnedItem]) -> Void) {
        let owner = target ?? self.owner
        let current = self.isWritable ? self.items : nil
        guard var items = owner == self.owner ? current : try? self.read(owner) else { return }
        change(&items)
        if owner == self.owner {
            self.items = items
        }
        if let url = self.fileURL(for: owner) {
            Self.write(items, to: url)
        }
    }

    private func adoptUnownedPins(for owner: LocalDataOwner) -> Bool {
        guard let directory, let target = self.fileURL(for: owner), let storageID = owner.storageID else { return false }
        let claim = directory.appendingPathComponent(".sidebar-pins-claim-\(storageID).json")
        if !FileManager.default.fileExists(atPath: claim.path) {
            try? FileManager.default.moveItem(at: directory.appendingPathComponent("sidebar-pins.json"), to: claim)
        }
        guard let data = try? Data(contentsOf: claim), let unowned = try? JSONDecoder().decode([SidebarPinnedItem].self, from: data),
              let owned = try? self.read(owner)
        else { return false }
        let known = Set(owned.map(\.identity))
        guard Self.write(owned + unowned.filter { !known.contains($0.identity) }, to: target) else { return false }
        try? FileManager.default.removeItem(at: claim)
        return true
    }

    private func fileURL(for owner: LocalDataOwner) -> URL? {
        guard let directory, let storageID = owner.storageID else { return nil }
        return directory.appendingPathComponent("sidebar-pins-\(storageID).json")
    }

    private func read(_ owner: LocalDataOwner) throws -> [SidebarPinnedItem] {
        guard let url = self.fileURL(for: owner) else { throw CocoaError(.fileNoSuchFile) }
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        do {
            return try JSONDecoder().decode([SidebarPinnedItem].self, from: Data(contentsOf: url))
        } catch {
            DiagnosticsLogger.ui.error("Failed to load sidebar pinned items: \(error.localizedDescription)")
            throw error
        }
    }

    @discardableResult
    private static func write(_ items: [SidebarPinnedItem], to url: URL) -> Bool {
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(items).write(to: url, options: .atomic)
            return true
        } catch {
            DiagnosticsLogger.ui.error("Failed to save sidebar pinned items: \(error.localizedDescription)")
            return false
        }
    }
}
