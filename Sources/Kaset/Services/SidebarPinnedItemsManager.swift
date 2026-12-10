import Foundation
import Observation

@MainActor
@Observable
final class SidebarPinnedItemsManager {
    struct RemovedPin {
        let item: SidebarPinnedItem
        let index: Int
    }

    static let shared = SidebarPinnedItemsManager(
        fileURL: UITestConfig.isUITestMode || UITestConfig.isRunningUnitTests
            ? nil
            : URL.applicationSupportDirectory.appendingPathComponent("Kaset/sidebar-pins.json")
    )

    private(set) var items: [SidebarPinnedItem] = []
    private let fileURL: URL?

    init(fileURL: URL?) {
        self.fileURL = fileURL
        guard let fileURL, let data = try? Data(contentsOf: fileURL) else { return }
        do {
            self.items = try JSONDecoder().decode([SidebarPinnedItem].self, from: data)
        } catch {
            DiagnosticsLogger.ui.error("Failed to load sidebar pinned items: \(error.localizedDescription)")
        }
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
            .map { RemovedPin(item: $0.element, index: $0.offset) }
        if !removed.isEmpty {
            self.update { $0.removeAll { $0.identity == identity } }
        }
        return removed
    }

    func restore(_ removedPins: [RemovedPin]) {
        let missing = removedPins.filter { !self.isPinned(contentId: $0.item.contentId) }
        guard !missing.isEmpty else { return }
        self.update { items in
            for pin in missing.sorted(by: { $0.index < $1.index }) {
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

    private func update(_ change: (inout [SidebarPinnedItem]) -> Void) {
        change(&self.items)
        guard let fileURL else { return }
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(self.items).write(to: fileURL, options: .atomic)
        } catch {
            DiagnosticsLogger.ui.error("Failed to save sidebar pinned items: \(error.localizedDescription)")
        }
    }
}
