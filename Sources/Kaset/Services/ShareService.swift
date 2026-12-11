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
        musicURL("playlist?list=", self.id, allowed: .urlQueryAllowed)
    }
}

extension Album {
    var shareURL: URL? {
        self.hasNavigableId ? musicURL("browse/", self.id, allowed: .urlPathAllowed) : nil
    }
}

extension Artist {
    var shareURL: URL? {
        self.publicChannelId.flatMap { musicURL("channel/", $0, allowed: .urlPathAllowed) }
    }
}

extension PodcastShow {
    var shareURL: URL? {
        self.hasNavigableId ? musicURL("browse/", self.id, allowed: .urlPathAllowed) : nil
    }
}
