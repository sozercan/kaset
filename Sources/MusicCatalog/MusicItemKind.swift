import Foundation

public enum MusicItemKind: Hashable, Sendable {
    case song
    case video
    case album
    case artist
    case profile
    case playlist
    case podcastShow
    case podcastEpisode

    private static let labels: [MusicItemKind: Set<String>] = [
        .song: ["song", "أغنية", "titel", "canción", "morceau", "lagu", "brano", "노래", "nummer", "utwór", "música", "трек", "låt", "şarkı", "пісня"],
        .video: ["video", "فيديو", "vídeo", "vidéo", "동영상", "wideo", "видео", "відео"],
        .artist: [
            "artist", "فنان", "interpret", "artista", "artiste", "artis", "아티스트",
            "artiest", "artysta", "исполнитель", "sanatçı", "виконавець",
        ],
        .profile: ["profile", "الملف الشخصي", "profil", "perfil", "profilo", "프로필", "profiel", "профиль", "профіль"],
        .playlist: [
            "playlist", "قائمة تشغيل", "lista de reproducción", "daftar putar", "재생목록",
            "afspeellijst", "playlista", "lista de reprodução", "плейлист", "spellista", "çalma listesi",
        ],
        .podcastShow: ["podcast", "بودكاست", "팟캐스트", "подкаст", "podd"],
        .podcastEpisode: [
            "episode", "podcast episode", "حلقة", "folge", "episodio", "épisode", "에피소드",
            "aflevering", "odcinek", "episódio", "выпуск", "avsnitt", "bölüm", "епізод",
        ],
    ]

    private static let videoTypes: Set<String> = [
        "MUSIC_VIDEO_TYPE_OMV", "MUSIC_VIDEO_TYPE_UGC", "MUSIC_VIDEO_TYPE_OFFICIAL_SOURCE_MUSIC",
    ]

    public init?(label: String) {
        let normalized = label.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let kind = Self.labels.first(where: { $0.value.contains(normalized) })?.key {
            self = kind
        } else if MusicReleaseKind(label: label) != nil {
            self = .album
        } else {
            return nil
        }
    }

    public init?(browseID: String, pageType: String?) {
        guard let kind = Self.kind(ofPageType: pageType) ?? Self.kind(ofBrowseID: browseID) else { return nil }
        self = kind
    }

    public init(playableLabeled label: MusicItemKind?, videoType: String?, linksToEpisode: Bool) {
        if linksToEpisode || label == .podcastEpisode || videoType == "MUSIC_VIDEO_TYPE_PODCAST_EPISODE" {
            self = .podcastEpisode
        } else {
            self = label == .video || videoType.map(Self.videoTypes.contains) == true ? .video : .song
        }
    }

    private static func kind(ofPageType pageType: String?) -> MusicItemKind? {
        switch pageType {
        case "MUSIC_PAGE_TYPE_ALBUM", "MUSIC_PAGE_TYPE_AUDIOBOOK": .album
        case "MUSIC_PAGE_TYPE_PLAYLIST": .playlist
        case "MUSIC_PAGE_TYPE_ARTIST", "MUSIC_PAGE_TYPE_LIBRARY_ARTIST": .artist
        case "MUSIC_PAGE_TYPE_USER_CHANNEL": .profile
        case "MUSIC_PAGE_TYPE_PODCAST_SHOW_DETAIL_PAGE": .podcastShow
        default: nil
        }
    }

    private static func kind(ofBrowseID id: String) -> MusicItemKind? {
        let rules: [(prefixes: [String], kind: MusicItemKind)] = [
            (["MPRE", "OLAK", "VLOLAK"], .album), (["VL", "PL", "VM", "RD"], .playlist), (["MPSPP"], .podcastShow),
            (["MPED"], .podcastEpisode), (["UC", "MPLAUC"], .artist),
        ]
        return rules.first { $0.prefixes.contains(where: id.hasPrefix) }?.kind
    }
}
