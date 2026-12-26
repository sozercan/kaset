import Foundation

struct NowPlayingLinks: Equatable {
    enum Kind: Equatable {
        case artist
        case album
    }

    let videoId: String
    var credit: Credit?
    var album: Album?

    init(track: Song?) {
        self.videoId = track?.videoId ?? ""
        self.credit = track?.artists.linked
        self.album = track?.linkedAlbum
    }

    static func primaryArtistName(of track: Song) -> String? {
        track.artists.lazy.compactMap { Self.trimmed($0.name) }.first
    }

    static func canSearch(for track: Song) -> Bool {
        !track.isEpisode && self.primaryArtistName(of: track) != nil
    }

    static func resolveArtist(for track: Song, client: any YTMusicClientProtocol) async -> Credit? {
        guard !track.isEpisode, let name = primaryArtistName(of: track),
              let response = try? await client.search(name, filter: .artists)
        else { return nil }
        return response.artists.first { Self.matches($0.name, name) }.map(Credit.artist)
    }

    static func resolveAlbum(for track: Song, client: any YTMusicClientProtocol) async -> Album? {
        guard !track.isEpisode, let artistName = primaryArtistName(of: track) else { return nil }
        if let title = track.album?.title,
           let response = try? await client.search("\(title) \(artistName)", filter: .albums),
           let album = response.albums.first(where: { album in
               album.id.isBrowsable && Self.matches(album.title, title) && album.artists.contains { Self.matches($0.name, artistName) }
           })
        {
            return album
        }
        guard let trackTitle = track.title,
              let response = try? await client.search("\(trackTitle) \(artistName)", filter: .songs)
        else { return nil }
        let match = response.songs.first { $0.videoId == track.videoId }
            ?? response.songs.first { song in
                Self.matches(song.title, trackTitle) && song.artists.contains { Self.matches($0.name, artistName) }
            }
        return match?.linkedAlbum
    }

    private static func trimmed(_ value: String) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func matches(_ title: String?, _ query: String) -> Bool {
        title?.trimmingCharacters(in: .whitespacesAndNewlines).localizedCaseInsensitiveCompare(query) == .orderedSame
    }
}

extension Song {
    var linkedAlbum: Album? {
        guard var album, album.id.isBrowsable else { return nil }
        album.thumbnailURL = album.thumbnailURL ?? self.thumbnailURL
        return album
    }
}
