import Foundation

struct QueueEntry: Identifiable, Hashable {
    enum Source: String, Hashable, Codable {
        case queued
        case suggested
    }

    let id: UUID
    let song: Song
    var source: Source

    init(id: UUID = UUID(), song: Song, source: Source = .queued) {
        self.id = id
        self.song = song
        self.source = source
    }

    func replacingSong(_ song: Song) -> QueueEntry {
        QueueEntry(id: self.id, song: song, source: self.source)
    }
}
