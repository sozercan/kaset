import Foundation

enum LibraryContentIdentity {
    static func playlistKey(for playlistID: String) -> String {
        playlistID.hasPrefix("VL") ? String(playlistID.dropFirst(2)) : playlistID
    }

    static func playlistKey(for playlist: Playlist) -> String {
        self.playlistKey(for: playlist.id)
    }

    static func artistKey(for artistID: String) -> String {
        Artist.publicChannelId(for: artistID) ?? artistID
    }

    static func albumKeys(for album: Album) -> Set<String> {
        Set([album.id, album.libraryTargetId].compactMap(\.self))
    }

    static func canonicalArtist(_ artist: Artist, libraryArtistID: String? = nil) -> Artist {
        let key = self.artistKey(for: libraryArtistID ?? artist.id)
        guard artist.id != key else { return artist }
        return Artist(
            id: key,
            name: artist.name,
            thumbnailURL: artist.thumbnailURL,
            subtitle: artist.subtitle,
            profileKind: artist.profileKind
        )
    }

    static func deduplicatedArtists(_ artists: [Artist]) -> [Artist] {
        var seen: Set<String> = []
        return artists.map { self.canonicalArtist($0) }.filter { seen.insert($0.id).inserted }
    }

    static func deduplicatedAlbums(_ albums: [Album]) -> [Album] {
        var seen: Set<String> = []
        return albums.filter { album in
            let keys = self.albumKeys(for: album)
            guard seen.isDisjoint(with: keys) else { return false }
            seen.formUnion(keys)
            return true
        }
    }

    static func deduplicatedPlaylists(_ playlists: [Playlist]) -> [Playlist] {
        var seen: Set<String> = []
        return playlists.filter { seen.insert(self.playlistKey(for: $0.id)).inserted }
    }

    static func mergingPartialAlbums(existing: [Album], incoming: [Album]) -> [Album] {
        var positions: [String: IndexSet] = [:]
        for album in incoming {
            for key in Self.albumKeys(for: album) {
                positions[key] = []
            }
        }

        var merged = existing
        var next = 0
        func firstIndex(matching keys: Set<String>) -> Int? {
            if let index = keys.compactMap({ positions[$0]?.first }).min() {
                return index
            }
            while next < merged.count {
                let index = next
                next += 1
                let album = merged[index]
                positions[album.id]?.insert(index)
                if let target = album.libraryTargetId {
                    positions[target]?.insert(index)
                }
                if keys.contains(album.id) || album.libraryTargetId.map(keys.contains) == true {
                    return index
                }
            }
            return nil
        }

        for album in incoming {
            guard let index = firstIndex(matching: Self.albumKeys(for: album)) else {
                merged.append(album)
                continue
            }
            let old = merged[index]
            let updated = Self.merged(existing: old, incoming: album)
            merged[index] = updated
            guard old.id != updated.id || old.libraryTargetId != updated.libraryTargetId else { continue }
            Self.albumKeys(for: old).forEach { positions[$0]?.remove(index) }
            Self.albumKeys(for: updated).forEach { positions[$0]?.insert(index) }
        }
        return merged
    }

    private static func merged(existing: Album, incoming: Album) -> Album {
        let incomingTitle = incoming.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let keepsTitle = incomingTitle.isEmpty || incomingTitle == "Unknown Album"
        return Album(
            id: existing.id.hasPrefix("MPRE") ? existing.id : incoming.id,
            title: keepsTitle ? existing.title : incoming.title,
            artists: incoming.artists.isEmpty ? existing.artists : incoming.artists,
            thumbnailURL: incoming.thumbnailURL ?? existing.thumbnailURL,
            year: incoming.year ?? existing.year,
            trackCount: incoming.trackCount ?? existing.trackCount,
            libraryTargetId: incoming.libraryTargetId ?? existing.libraryTargetId
                ?? [incoming.id, existing.id].first { $0.hasPrefix("OLAK") }
        )
    }
}
