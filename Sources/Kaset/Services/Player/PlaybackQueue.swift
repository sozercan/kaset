import Foundation

struct PlaybackQueue: Equatable {
    enum Order: Equatable {
        case natural
        case shuffled(original: [QueueEntry])
    }

    private(set) var entries: [QueueEntry]
    private(set) var currentIndex: Int
    private(set) var hasStartedCurrent = false
    var order: Order

    init(entries: [QueueEntry] = [], currentIndex: Int = 0, order: Order = .natural) {
        self.entries = entries
        self.currentIndex = Self.clamped(currentIndex, count: entries.count)
        self.order = order
    }

    init(songs: [Song], currentIndex: Int = 0) {
        self.init(entries: songs.map { QueueEntry(song: $0) }, currentIndex: currentIndex)
    }

    var isEmpty: Bool {
        self.entries.isEmpty
    }

    var songs: [Song] {
        self.entries.map(\.song)
    }

    var current: QueueEntry? {
        self.entries[safe: self.currentIndex]
    }

    var upcomingCount: Int {
        max(0, self.entries.count - self.currentIndex - 1)
    }

    var hasDuplicates: Bool {
        Set(self.entries.map(\.song.videoId)).count != self.entries.count
    }

    var naturalOrder: [QueueEntry] {
        guard case let .shuffled(original) = self.order else { return self.entries }
        let live = Dictionary(self.entries.map { ($0.id, $0) }) { first, _ in first }
        let originalIDs = Set(original.map(\.id))
        return original.compactMap { live[$0.id] } + self.entries.filter { !originalIDs.contains($0.id) }
    }

    func index(of id: UUID) -> Int? {
        self.entries.firstIndex { $0.id == id }
    }

    func entry(id: UUID) -> QueueEntry? {
        self.entries.first { $0.id == id }
    }

    func entry(after id: UUID?, wrapping: Bool) -> QueueEntry? {
        guard let id, let source = self.index(of: id), let next = self.index(after: source, wrapping: wrapping) else { return nil }
        return self.entries[next]
    }

    func index(after index: Int, wrapping: Bool) -> Int? {
        if index + 1 < self.entries.count {
            return index + 1
        }
        return wrapping && !self.entries.isEmpty ? 0 : nil
    }

    func entry(following playing: NowPlaying?, wrapping: Bool) -> QueueEntry? {
        if let id = playing?.queuedID {
            return self.entry(after: id, wrapping: wrapping)
        }
        return playing != nil && self.hasStartedCurrent ? self.entry(after: self.current?.id, wrapping: wrapping) : self.current
    }

    mutating func start(_ id: UUID) {
        guard let index = self.index(of: id) else { return }
        self.currentIndex = index
        self.hasStartedCurrent = true
    }

    mutating func replaceEntries(_ newEntries: [QueueEntry]) {
        let ids = Set(newEntries.map(\.id))
        let removedBefore = self.entries.prefix(self.currentIndex).count { !ids.contains($0.id) }
        let kept = self.current.flatMap { current in newEntries.firstIndex { $0.id == current.id } }
        let anchor = kept ?? self.currentIndex - removedBefore
        if kept == nil {
            self.hasStartedCurrent = !newEntries.isEmpty && anchor >= newEntries.count
        }
        self.entries = newEntries
        self.currentIndex = Self.clamped(anchor, count: newEntries.count)
    }

    mutating func append(_ newEntries: [QueueEntry]) {
        self.replaceEntries(self.entries + newEntries)
    }

    mutating func insertNext(_ newEntries: [QueueEntry], whilePlaying playing: NowPlaying? = nil) {
        if let playing, playing.queuedID == nil, !self.hasStartedCurrent {
            self.entries.insert(contentsOf: newEntries, at: self.currentIndex)
            return
        }
        var updated = self.entries
        updated.insert(contentsOf: newEntries, at: min(self.currentIndex + 1, updated.count))
        self.replaceEntries(updated)
    }

    mutating func insert(_ newEntries: [QueueEntry], after id: UUID) {
        guard let index = self.index(of: id) else { return }
        var updated = self.entries
        updated.insert(contentsOf: newEntries, at: index + 1)
        self.replaceEntries(updated)
    }

    mutating func remove(where shouldRemove: (QueueEntry) -> Bool) {
        self.replaceEntries(self.entries.filter { !shouldRemove($0) })
    }

    mutating func move(_ id: UUID, before targetID: UUID?) -> Bool {
        guard id != targetID, let source = self.index(of: id) else { return false }
        var updated = self.entries
        let moved = updated.remove(at: source)
        let destination = targetID.flatMap { target in updated.firstIndex { $0.id == target } } ?? updated.endIndex
        updated.insert(moved, at: destination)
        guard updated != self.entries else { return false }
        guard !self.hasStartedCurrent else {
            self.replaceEntries(updated)
            return true
        }
        let targetIndex = targetID.flatMap(self.index(of:)) ?? self.entries.endIndex
        let boundary = self.currentIndex - (source < self.currentIndex ? 1 : 0) + (targetIndex < self.currentIndex ? 1 : 0)
        self.entries = updated
        self.hasStartedCurrent = boundary >= updated.count
        self.currentIndex = Self.clamped(boundary, count: updated.count)
        return true
    }

    mutating func removeDuplicates(preferring preferredID: UUID?) {
        let preferred = preferredID.flatMap(self.entry(id:))
        let currentVideoId = self.current?.song.videoId
        var seen = Set<String>()
        let deduplicated = self.entries.compactMap { entry -> QueueEntry? in
            guard seen.insert(entry.song.videoId).inserted else { return nil }
            return preferred?.song.videoId == entry.song.videoId ? preferred : entry
        }
        let currentID = self.current?.id
        self.entries = deduplicated
        let anchor = currentID.flatMap(self.index(of:))
            ?? deduplicated.firstIndex { $0.song.videoId == currentVideoId }
        self.currentIndex = Self.clamped(anchor ?? self.currentIndex, count: deduplicated.count)
    }

    mutating func replaceUpcoming(after id: UUID, with newEntries: [QueueEntry]) {
        guard let index = self.index(of: id) else { return }
        self.replaceEntries(Array(self.entries[...max(index, self.currentIndex)]) + newEntries)
    }

    mutating func shuffle(rememberingOrder: Bool) {
        guard self.entries.count > 1 else { return }
        if rememberingOrder {
            self.order = .shuffled(original: self.entries)
        }
        var rest = self.entries
        let first = rest.remove(at: self.currentIndex)
        self.entries = [first] + rest.shuffled()
        self.currentIndex = 0
    }

    mutating func unshuffle() {
        guard case let .shuffled(original) = self.order else { return }
        let live = Dictionary(self.entries.map { ($0.id, $0) }) { first, _ in first }
        var restored = original.compactMap { live[$0.id] }
        let restoredIDs = Set(restored.map(\.id))
        if let current = self.current, !restoredIDs.contains(current.id) {
            let preceding = Set(self.entries.prefix(self.currentIndex).map(\.id))
            restored = restored.filter { preceding.contains($0.id) } + [current] + restored.filter { !preceding.contains($0.id) }
        }
        let placed = Set(restored.map(\.id))
        self.order = .natural
        self.replaceEntries(restored + self.entries.filter { !placed.contains($0.id) })
    }

    mutating func mapSongs(_ transform: (Song) -> Song) {
        self.entries = self.entries.map { $0.replacingSong(transform($0.song)) }
        if case let .shuffled(original) = self.order {
            self.order = .shuffled(original: original.map { $0.replacingSong(transform($0.song)) })
        }
    }

    mutating func updateSong(id: UUID, _ transform: (Song) -> Song) {
        guard let index = self.index(of: id) else { return }
        self.entries[index] = self.entries[index].replacingSong(transform(self.entries[index].song))
    }

    func strippingSuggestions(keeping keptID: UUID?) -> PlaybackQueue {
        var stripped = self
        stripped.remove { $0.source == .suggested && $0.id != keptID }
        if case let .shuffled(original) = stripped.order {
            stripped.order = .shuffled(original: original.filter { $0.source != .suggested || $0.id == keptID })
        }
        return stripped
    }

    private static func clamped(_ index: Int, count: Int) -> Int {
        min(max(index, 0), max(count - 1, 0))
    }
}
