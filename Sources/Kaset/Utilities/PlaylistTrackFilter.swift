import Foundation

actor PlaylistTrackFilter {
    struct Fields: Equatable, Sendable {
        let title: String
        let artists: [String]
        let fallbackArtist: String?
        let album: String?

        init(_ song: Song, fallbackArtist: String?, fallbackAlbum: String?) {
            self.title = song.title
            self.artists = song.artists.map(\.name)
            self.fallbackArtist = fallbackArtist
            self.album = song.album?.title.nonEmpty ?? fallbackAlbum
        }

        func normalized() -> String {
            var names = self.artists.compactMap(TrackArtistSubtitle.cleanedName)
            if names.isEmpty, let fallback = TrackArtistSubtitle.cleanedName(self.fallbackArtist) { names.append(fallback) }
            return ([self.title] + names + [self.album ?? ""]).joined(separator: "\u{0}")
                .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
        }
    }

    private var index: [(fields: Fields, text: String)] = []

    func matches(_ tracks: [Fields], query: String) throws -> [Int] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
        if self.index.count > tracks.count { self.index.removeLast(self.index.count - tracks.count) }
        var matches: [Int] = []
        for (offset, track) in tracks.enumerated() {
            try Task.checkCancellation()
            if offset == self.index.count {
                self.index.append((track, track.normalized()))
            } else if self.index[offset].fields != track {
                self.index[offset] = (track, track.normalized())
            }
            if needle.isEmpty || self.index[offset].text.contains(needle) { matches.append(offset) }
        }
        return matches
    }
}
