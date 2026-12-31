import Foundation

actor PlaylistTrackFilter {
    final class Source: Equatable, Sendable {
        let tracks: [Song]
        let fallbackArtist: String?
        let fallbackAlbum: String?

        init(tracks: [Song], fallbackArtist: String? = nil, fallbackAlbum: String? = nil) {
            self.tracks = tracks
            self.fallbackArtist = fallbackArtist
            self.fallbackAlbum = fallbackAlbum
        }

        static func == (lhs: Source, rhs: Source) -> Bool {
            lhs === rhs || (lhs.tracks.count == rhs.tracks.count && lhs.extends(rhs))
        }

        func extends(_ previous: Source) -> Bool {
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
        if source !== self.indexed, !source.extends(self.indexed) { self.index.removeAll(keepingCapacity: true) }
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
