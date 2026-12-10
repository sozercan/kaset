import Foundation

enum TrackArtistSubtitle {
    static func isRedundant(trackArtists: [String], albumArtists: [String]) -> Bool {
        let track = Set(trackArtists.map { $0.lowercased() })
        let album = Set(albumArtists.map { $0.lowercased() })
        return !track.isEmpty && track == album
    }

    static func cleanedName(_ name: String?) -> String? {
        guard var name = name?.trimmingCharacters(in: .whitespacesAndNewlines), name != "Album" else { return nil }
        if name.hasPrefix("Album, ") {
            name = String(name.dropFirst(7))
        } else if name.contains("Album,"), let suffix = name.split(separator: ",", maxSplits: 1).dropFirst().first {
            name = suffix.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return name.isEmpty ? nil : name
    }

    static func cleaned(_ artist: Artist?) -> Artist? {
        guard let artist, let name = cleanedName(artist.name) else { return nil }
        return Artist(
            id: artist.id,
            name: name,
            thumbnailURL: artist.thumbnailURL,
            subtitle: artist.subtitle,
            profileKind: artist.profileKind
        )
    }

    static func unique(_ artists: [Artist]) -> [Artist] {
        var seen = Set<String>()
        return artists.compactMap(Self.cleaned).filter { artist in
            seen.insert(artist.hasNavigableId ? artist.id : artist.name.lowercased()).inserted
        }
    }
}
