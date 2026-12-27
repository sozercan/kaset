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
        guard !incoming.isEmpty else { return existing }
        var candidates: [String: [Int]] = [:]
        for album in incoming {
            candidates[album.id] = []
            if let target = album.libraryTargetId {
                candidates[target] = []
            }
        }
        for index in existing.indices.reversed() {
            let album = existing[index]
            candidates[album.id]?.append(index)
            if let target = album.libraryTargetId {
                candidates[target]?.append(index)
            }
        }

        var merged = existing
        func firstIndex(for key: String) -> Int? {
            while let index = candidates[key]?.last {
                let album = merged[index]
                if album.id == key || album.libraryTargetId == key { return index }
                candidates[key]?.removeLast()
            }
            return nil
        }

        for album in incoming {
            let keys = Self.albumKeys(for: album)
            let index = keys.compactMap(firstIndex).min() ?? merged.count
            if index == merged.count {
                merged.append(album)
            } else {
                merged[index] = Self.merged(existing: merged[index], incoming: album)
            }
            for key in keys where candidates[key]?.last != index {
                candidates[key]?.append(index)
            }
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
