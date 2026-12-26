import Foundation

struct PlaylistEntry {
    struct Occurrence: Hashable {
        let setVideoId: String?
        let videoId: String
    }

    let setVideoId: String?
    var song: Song

    init(_ song: Song, setVideoId: String? = nil) {
        self.song = song
        self.setVideoId = setVideoId
    }

    var occurrence: Occurrence {
        Occurrence(setVideoId: self.setVideoId, videoId: self.song.videoId)
    }
}

extension [PlaylistEntry] {
    func adding(_ page: [PlaylistEntry]) -> [PlaylistEntry] {
        let known = Set(self.compactMap(\.setVideoId))
        return self + page.filter { entry in entry.setVideoId.map { !known.contains($0) } ?? true }
    }

    func remaining(after initial: [PlaylistEntry]) -> [PlaylistEntry] {
        var unmatched = Dictionary(initial.map { ($0.occurrence, 1) }, uniquingKeysWith: +)
        return self.filter { entry in
            guard let count = unmatched[entry.occurrence], count > 0 else { return true }
            unmatched[entry.occurrence] = count - 1
            return false
        }
    }
}
