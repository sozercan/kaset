import Foundation

struct PersistedPlaybackSession: Codable, Hashable {
    static let guestScope = "guest"
    static let authenticatedScope = "authenticated"

    var queue: [Song]
    var entrySources: [QueueEntry.Source] = []
    var currentIndex: Int
    var currentVideoId: String?
    var progress: TimeInterval
    var duration: TimeInterval
    let ownerScope: String?
    var shuffleMode: MusicShuffleMode?
    var preShuffleQueue: [Song] = []
    var preShuffleEntrySources: [QueueEntry.Source] = []
    var preShuffleActiveIndex: Int?
    var preShuffleEntryIndices: [Int] = []
    var excludesSuggestions = false

    init(
        queue: PlaybackQueue,
        currentID: UUID?,
        clock: (progress: TimeInterval, duration: TimeInterval),
        currentVideoId: String?,
        ownerScope: String,
        shuffleMode: MusicShuffleMode
    ) {
        let strip = ownerScope == Self.guestScope
        let songs: ([QueueEntry]) -> [Song] = { entries in entries.map { strip ? QueueSongMetadata.strippingAccountMetadata($0.song) : $0.song } }
        let index = currentID.flatMap(queue.index(of:)) ?? queue.currentIndex
        self.queue = songs(queue.entries)
        self.entrySources = queue.entries.map(\.source)
        self.currentIndex = index
        self.currentVideoId = currentVideoId ?? queue.entries[safe: index]?.song.videoId
        self.duration = clock.duration
        self.progress = clock.duration > 0 ? min(max(clock.progress, 0), clock.duration) : max(clock.progress, 0)
        self.ownerScope = ownerScope
        self.shuffleMode = shuffleMode
        self.excludesSuggestions = queue.excludesSuggestions
        guard case let .shuffled(original) = queue.order else { return }
        self.preShuffleQueue = songs(original)
        self.preShuffleEntrySources = original.map(\.source)
        self.preShuffleActiveIndex = currentID.flatMap { id in original.firstIndex { $0.id == id } }
        let indices = Dictionary(queue.entries.enumerated().map { ($1.id, $0) }) { first, _ in first }
        self.preShuffleEntryIndices = original.compactMap { indices[$0.id] }
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.queue = try container.decode([Song].self, forKey: .queue)
        self.entrySources = try container.decodeIfPresent([QueueEntry.Source].self, forKey: .entrySources) ?? []
        self.currentIndex = try container.decode(Int.self, forKey: .currentIndex)
        self.currentVideoId = try container.decodeIfPresent(String.self, forKey: .currentVideoId)
        self.progress = try container.decode(TimeInterval.self, forKey: .progress)
        self.duration = try container.decode(TimeInterval.self, forKey: .duration)
        self.ownerScope = try container.decodeIfPresent(String.self, forKey: .ownerScope)
        self.shuffleMode = try container.decodeIfPresent(MusicShuffleMode.self, forKey: .shuffleMode)
        self.preShuffleQueue = try container.decodeIfPresent([Song].self, forKey: .preShuffleQueue) ?? []
        self.preShuffleEntrySources = try container.decodeIfPresent([QueueEntry.Source].self, forKey: .preShuffleEntrySources) ?? []
        self.preShuffleActiveIndex = try container.decodeIfPresent(Int.self, forKey: .preShuffleActiveIndex)
        self.preShuffleEntryIndices = try container.decodeIfPresent([Int].self, forKey: .preShuffleEntryIndices) ?? []
        self.excludesSuggestions = try container.decodeIfPresent(Bool.self, forKey: .excludesSuggestions) ?? false
    }

    func restoredQueue() -> PlaybackQueue? {
        let songs = self.ownerScope == Self.guestScope ? self.queue.map(QueueSongMetadata.strippingAccountMetadata) : self.queue
        guard !songs.isEmpty else { return nil }
        let sources = self.entrySources.count == songs.count ? self.entrySources : []
        let entries = songs.enumerated().map { QueueEntry(song: $1, source: sources[safe: $0] ?? .queued) }
        let index = songs.indices.contains(self.currentIndex)
            ? self.currentIndex
            : self.currentVideoId.flatMap { id in songs.firstIndex { $0.videoId == id } } ?? min(max(self.currentIndex, 0), songs.count - 1)
        let original = self.restoredOriginalOrder(entries: entries, currentIndex: index)
        var queue = PlaybackQueue(entries: entries, currentIndex: index, order: original.isEmpty ? .natural : .shuffled(original: original))
        queue.excludesSuggestions = self.excludesSuggestions
        return queue
    }

    private func restoredOriginalOrder(entries: [QueueEntry], currentIndex: Int) -> [QueueEntry] {
        let songs = self.preShuffleQueue
        guard !songs.isEmpty else { return [] }
        let sources = self.preShuffleEntrySources
        let indices = self.preShuffleEntryIndices
        if indices.count == songs.count, Set(indices).count == indices.count,
           indices.enumerated().allSatisfy({ entries[safe: $1]?.song.videoId == songs[$0].videoId })
        {
            return indices.enumerated().map { QueueEntry(id: entries[$1].id, song: entries[$1].song, source: sources[safe: $0] ?? entries[$1].source) }
        }
        var available = Dictionary(grouping: entries.indices.reversed()) { entries[$0].song.videoId }
        let currentVideoId = entries[currentIndex].song.videoId
        return songs.enumerated().compactMap { offset, song -> QueueEntry? in
            let entry: QueueEntry
            if offset == self.preShuffleActiveIndex, let position = available[currentVideoId]?.firstIndex(of: currentIndex) {
                available[currentVideoId]?.remove(at: position)
                entry = entries[currentIndex]
            } else {
                guard let match = available[song.videoId]?.popLast() else { return nil }
                entry = entries[match]
            }
            return QueueEntry(id: entry.id, song: entry.song, source: sources[safe: offset] ?? entry.source)
        }
    }
}

extension PersistedPlaybackSession {
    struct Encoded {
        let session: Data
        let queue: Data
    }

    func encoded() -> Encoded? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let session = try? encoder.encode(self), let queue = try? encoder.encode(self.queue) else { return nil }
        return Encoded(session: session, queue: queue)
    }

    @concurrent
    func encodedInBackground() async -> Encoded? {
        Task.isCancelled ? nil : self.encoded()
    }
}
