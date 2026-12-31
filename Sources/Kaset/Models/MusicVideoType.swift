import Foundation

enum MusicVideoType: String, Codable {
    case omv = "MUSIC_VIDEO_TYPE_OMV"
    case atv = "MUSIC_VIDEO_TYPE_ATV"
    case ugc = "MUSIC_VIDEO_TYPE_UGC"
    case officialSourceMusic = "MUSIC_VIDEO_TYPE_OFFICIAL_SOURCE_MUSIC"
    case podcastEpisode = "MUSIC_VIDEO_TYPE_PODCAST_EPISODE"

    var hasVideoContent: Bool {
        [.omv, .ugc, .officialSourceMusic].contains(self)
    }
}
