import CoreTransferable
import Foundation

struct Song: Identifiable, Codable, Hashable {
    let id: String
    var title: String
    var artists: [Artist]
    var album: Album?
    var duration: TimeInterval?
    var thumbnailURL: URL?
    let videoId: String
    var isPlayable = true
    var hasVideo: Bool?
    var musicVideoType: MusicVideoType?
    var likeStatus: LikeStatus?
    var isInLibrary: Bool?
    var feedbackTokens: FeedbackTokens?
    var isExplicit: Bool?
    var playlistSetVideoId: String?
    var audioTrackVideoId: String?
    var videoCounterpartId: String?

    static func == (lhs: Song, rhs: Song) -> Bool {
        lhs.videoId == rhs.videoId
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(self.videoId)
    }

    static func placeholder(videoId: String) -> Song {
        Song(id: videoId, title: "Loading...", artists: [], videoId: videoId)
    }

    var preferredAudioVideoId: String {
        self.audioTrackVideoId ?? self.videoId
    }

    var hasVideoContent: Bool {
        (self.musicVideoType?.hasVideoContent ?? self.hasVideo ?? false) || self.videoCounterpartId != nil
    }

    func replacingDisplayMetadata(title: String, artists: [Artist], thumbnailURL: URL?) -> Song {
        var song = self
        song.title = title
        song.artists = artists
        song.thumbnailURL = thumbnailURL
        return song
    }

    var artistsDisplay: String {
        self.artists.map(\.name).joined(separator: ", ")
    }

    var durationDisplay: String {
        guard let duration else { return "--:--" }
        return String(format: "%d:%02d", Int(duration) / 60, Int(duration) % 60)
    }

    var fallbackThumbnailURL: URL? {
        URL(string: "https://i.ytimg.com/vi/\(self.videoId)/hqdefault.jpg")
    }

    var wideHighQualityThumbnailURL: URL? {
        URL(string: "https://i.ytimg.com/vi/\(self.videoId)/hq720.jpg?kaset=wide-v2")
    }
}

extension Song {
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(String.self, forKey: .id)
        self.title = try container.decode(String.self, forKey: .title)
        self.artists = try container.decode([Artist].self, forKey: .artists)
        self.album = try container.decodeIfPresent(Album.self, forKey: .album)
        self.duration = try container.decodeIfPresent(TimeInterval.self, forKey: .duration)
        self.thumbnailURL = try container.decodeIfPresent(URL.self, forKey: .thumbnailURL)
        self.videoId = try container.decode(String.self, forKey: .videoId)
        self.isPlayable = try container.decodeIfPresent(Bool.self, forKey: .isPlayable) ?? true
        self.hasVideo = try container.decodeIfPresent(Bool.self, forKey: .hasVideo)
        self.musicVideoType = try container.decodeIfPresent(MusicVideoType.self, forKey: .musicVideoType)
        self.likeStatus = try container.decodeIfPresent(LikeStatus.self, forKey: .likeStatus)
        self.isInLibrary = try container.decodeIfPresent(Bool.self, forKey: .isInLibrary)
        self.feedbackTokens = try container.decodeIfPresent(FeedbackTokens.self, forKey: .feedbackTokens)
        self.isExplicit = try container.decodeIfPresent(Bool.self, forKey: .isExplicit)
        self.playlistSetVideoId = try container.decodeIfPresent(String.self, forKey: .playlistSetVideoId)
        self.audioTrackVideoId = try container.decodeIfPresent(String.self, forKey: .audioTrackVideoId)
        self.videoCounterpartId = try container.decodeIfPresent(String.self, forKey: .videoCounterpartId)
        if self.musicVideoType == .atv, self.videoCounterpartId == nil, self.hasVideo == false {
            self.hasVideo = nil
        }
    }
}

extension Song: Transferable {
    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(for: Song.self, contentType: .data)
    }
}
