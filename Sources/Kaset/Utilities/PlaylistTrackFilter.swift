import Foundation

actor PlaylistTrackFilter {
    struct Source: Equatable, Sendable {
        let tracks: [Song]
        var fallbackArtist: String?
        var fallbackAlbum: String?

        static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.tracks.count == rhs.tracks.count && lhs.extends(rhs)
        }

        func extends(_ previous: Self) -> Bool {
            self.fallbackArtist == previous.fallbackArtist && self.fallbackAlbum == previous.fallbackAlbum
                && self.tracks.starts(with: previous.tracks) { new, old in
                    new.title == old.title && new.album?.title == old.album?.title
                        && new.artists.elementsEqual(old.artists) { $0.name == $1.name }
                }
        }

        func normalized(at index: Int) -> String {
            let song = self.tracks[index]
            var names = song.artists.compactMap { TrackArtistSubtitle.cleanedName($0.name) }
            if names.isEmpty, let fallback = TrackArtistSubtitle.cleanedName(self.fallbackArtist) { names.append(fallback) }
            return ([song.title] + names + [song.album?.title.nonEmpty ?? self.fallbackAlbum ?? ""]).joined(separator: "\u{0}")
                .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
        }
    }

    private var indexed = Source(tracks: [])
    private var index: [String] = []

    func matches(_ source: Source, query: String) throws -> [Int] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
        if !source.extends(self.indexed) { self.index.removeAll(keepingCapacity: true) }
        self.indexed = source
        var matches: [Int] = []
        for offset in source.tracks.indices {
            try Task.checkCancellation()
            if offset == self.index.count {
                self.index.append(source.normalized(at: offset))
            }
            if needle.isEmpty || self.index[offset].contains(needle) { matches.append(offset) }
        }
        return matches
    }
}
