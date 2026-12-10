import Foundation

struct NowPlayingLinks: Equatable {
    enum Kind: Equatable {
        case artist
        case album
    }

    let videoId: String
    var artist: Artist?
    var album: Playlist?

    init(track: Song?) {
        self.videoId = track?.videoId ?? ""
        self.artist = track?.artists.first(where: \.hasNavigableId)
        self.album = track?.album.flatMap { $0.hasNavigableId ? Self.playlist(from: $0, track: track) : nil }
    }

    static func primaryArtistName(of track: Song) -> String? {
        track.artists.lazy.compactMap { Self.trimmed($0.name) }.first
    }

    static func resolveArtist(for track: Song, client: any YTMusicClientProtocol) async -> Artist? {
        guard let name = primaryArtistName(of: track),
              let response = try? await client.search(name, filter: .artists)
        else { return nil }
        return response.artists.first { $0.hasNavigableId && Self.matches($0.name, name) }
    }

    static func resolveAlbum(for track: Song, client: any YTMusicClientProtocol) async -> Playlist? {
        guard let artistName = primaryArtistName(of: track) else { return nil }
        if let title = track.album?.title,
           let response = try? await client.search("\(title) \(artistName)", filter: .albums),
           let album = response.albums.first(where: { album in
               album.hasNavigableId && Self.matches(album.title, title) && (album.artists ?? []).contains { Self.matches($0.name, artistName) }
           })
        {
            return Self.playlist(from: album, track: track)
        }
        guard let response = try? await client.search("\(track.title) \(artistName)", filter: .songs) else { return nil }
        let match = response.songs.first { $0.videoId == track.videoId }
            ?? response.songs.first { song in
                Self.matches(song.title, track.title) && song.artists.contains { Self.matches($0.name, artistName) }
            }
        guard let match, let album = match.album, album.hasNavigableId else { return nil }
        return Self.playlist(from: album, track: match)
    }

    private static func playlist(from album: Album, track: Song?) -> Playlist {
        Playlist(
            id: album.id,
            title: album.title,
            description: nil,
            thumbnailURL: album.thumbnailURL ?? track?.thumbnailURL,
            trackCount: album.trackCount,
            author: Artist.inline(name: album.artistsDisplay, namespace: "album-artist"),
            libraryTargetId: album.libraryTargetId
        )
    }

    private static func trimmed(_ value: String) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func matches(_ title: String, _ query: String) -> Bool {
        title.trimmingCharacters(in: .whitespacesAndNewlines).localizedCaseInsensitiveCompare(query) == .orderedSame
    }
}
