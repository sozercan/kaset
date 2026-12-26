import Foundation

enum URLHandler {
    enum ParsedContent: Equatable {
        case song(videoId: String)
        case playlist(id: PlaylistID)
        case album(id: AlbumID)
        case artist(id: ChannelID)
        case youtubeVideo(videoId: String, startAt: Double? = nil)
    }

    static func parse(_ url: URL) -> ParsedContent? {
        let host = url.host?.lowercased() ?? ""
        let query = Query(url: url)
        if url.scheme == "kaset" {
            return self.parseKaset(host: host, query: query)
        }
        if host == "music.youtube.com" || host == "www.music.youtube.com" {
            return self.parseYouTubeMusic(path: url.path, query: query)
        }
        if host == "youtu.be" {
            return url.pathComponents.dropFirst().first.map { .youtubeVideo(videoId: $0, startAt: query.startTime) }
        }
        guard ["youtube.com", "www.youtube.com", "m.youtube.com"].contains(host), url.path.lowercased() == "/watch" else { return nil }
        return query["v"].map { .youtubeVideo(videoId: $0, startAt: query.startTime) }
    }

    private static func parseKaset(host: String, query: Query) -> ParsedContent? {
        switch host {
        case "open":
            guard let url = query["url"].flatMap(URL.init(string:)), ["http", "https"].contains(url.scheme?.lowercased()) else { return nil }
            return self.parse(url)
        case "play": return query["v"].map { .song(videoId: $0) }
        case "playlist": return query["list"].map { .playlist(id: PlaylistID($0)) }
        case "album": return query["id"].map { .album(id: AlbumID($0)) }
        case "artist": return query["id"].map { .artist(id: ChannelID($0)) }
        default: return nil
        }
    }

    private static func parseYouTubeMusic(path: String, query: Query) -> ParsedContent? {
        let lowercasedPath = path.lowercased()
        if lowercasedPath.hasPrefix("/watch"), let videoId = query["v"] {
            return .song(videoId: videoId)
        }
        if lowercasedPath.hasPrefix("/playlist"), let listId = query["list"] {
            let albumID = AlbumID(listId)
            return albumID.audioPlaylistID == nil ? .playlist(id: PlaylistID(listId)) : .album(id: albumID)
        }
        if let channelId = self.suffix(of: path, after: "/channel/") {
            return .artist(id: ChannelID(channelId))
        }
        switch self.suffix(of: path, after: "/browse/").flatMap({ BrowseTarget(browseId: $0) }) {
        case let .playlist(id): return .playlist(id: id)
        case let .album(id): return .album(id: id)
        case let .artist(id), let .profile(id): return .artist(id: id)
        case .podcastShow, .podcastEpisode, nil: return nil
        }
    }

    private static func suffix(of path: String, after prefix: String) -> String? {
        guard path.lowercased().hasPrefix(prefix), path.count > prefix.count else { return nil }
        return String(path.dropFirst(prefix.count))
    }

    private struct Query {
        let items: [URLQueryItem]

        init(url: URL) {
            self.items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        }

        var startTime: Double? {
            guard let value = self["t"] ?? self["start"], !value.isEmpty, value.utf8.count <= 10 else { return nil }
            if value.wholeMatch(of: /[0-9]+/) != nil {
                return Double(value)
            }
            guard let match = value.wholeMatch(of: /(?:([0-9]+)h)?(?:([0-9]+)m)?(?:([0-9]+)s)?/) else { return nil }
            let hours = match.1.flatMap { Double($0) } ?? 0
            let minutes = match.2.flatMap { Double($0) } ?? 0
            let seconds = match.3.flatMap { Double($0) } ?? 0
            return hours * 3600 + minutes * 60 + seconds
        }

        subscript(name: String) -> String? {
            self.items.first { $0.name == name }?.value.flatMap { $0.isEmpty ? nil : $0 }
        }
    }
}
