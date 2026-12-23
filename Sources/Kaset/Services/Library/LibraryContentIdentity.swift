import Foundation

enum LibraryContentIdentity {
    static func artistKey(for artistID: String) -> String {
        Artist.publicChannelId(for: artistID) ?? artistID
    }

    static func albumKeys(for album: Album) -> Set<String> {
        Set([album.id.rawValue, album.libraryTargetId?.rawValue].compactMap(\.self))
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
        var seen: Set<PlaylistID> = []
        return playlists.filter { seen.insert($0.id).inserted }
    }

    static func mergingPartialAlbums(existing: [Album], incoming: [Album]) -> [Album] {
        incoming.reduce(into: existing) { merged, album in
            let keys = self.albumKeys(for: album)
            if let index = merged.firstIndex(where: { !self.albumKeys(for: $0).isDisjoint(with: keys) }) {
                merged[index] = self.merged(existing: merged[index], incoming: album)
            } else {
                merged.append(album)
            }
        }
    }

    private static func merged(existing: Album, incoming: Album) -> Album {
        let incomingTitle = incoming.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let keepsTitle = incomingTitle.isEmpty || incomingTitle == "Unknown Album"
        return Album(
            id: existing.id.audioPlaylistID == nil ? existing.id : incoming.id,
            title: keepsTitle ? existing.title : incoming.title,
            artists: incoming.artists.isEmpty ? existing.artists : incoming.artists,
            thumbnailURL: incoming.thumbnailURL ?? existing.thumbnailURL,
            year: incoming.year ?? existing.year,
            trackCount: incoming.trackCount ?? existing.trackCount,
            libraryTargetId: incoming.libraryTargetId ?? existing.libraryTargetId
                ?? incoming.id.audioPlaylistID ?? existing.id.audioPlaylistID,
            kind: incoming.kind ?? existing.kind
        )
    }
}
