import Foundation

private func musicURL(_ path: String, _ id: String, allowed: CharacterSet) -> URL? {
    id.addingPercentEncoding(withAllowedCharacters: allowed).flatMap { URL(string: "https://music.youtube.com/\(path)\($0)") }
}

extension Song {
    var shareURL: URL? {
        musicURL("watch?v=", self.videoId, allowed: .urlQueryAllowed)
    }
}

extension Playlist {
    var shareURL: URL? {
        musicURL("playlist?list=", self.id.rawValue, allowed: .urlQueryAllowed)
    }
}

extension Album {
    var shareURL: URL? {
        if let playlistID = self.id.audioPlaylistID {
            return musicURL("playlist?list=", playlistID.rawValue, allowed: .urlQueryAllowed)
        }
        return self.id.isBrowsable ? musicURL("browse/", self.id.rawValue, allowed: .urlPathAllowed) : nil
    }
}

extension Artist {
    var shareURL: URL? {
        self.id.isChannel ? musicURL("channel/", self.id.rawValue, allowed: .urlPathAllowed) : nil
    }
}

extension PodcastShow {
    var shareURL: URL? {
        musicURL("browse/", self.id, allowed: .urlPathAllowed)
    }
}
