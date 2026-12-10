import Foundation

enum SearchContentKind {
    case song
    case video
    case album
    case audiobook
    case artist
    case profile
    case playlist
    case podcastShow
    case podcastEpisode

    private static let labels: [SearchContentKind: Set<String>] = [
        .song: ["song", "أغنية", "titel", "canción", "morceau", "lagu", "brano", "노래", "nummer", "utwór", "música", "трек", "låt", "şarkı", "пісня"],
        .video: ["video", "فيديو", "vídeo", "vidéo", "동영상", "wideo", "видео", "відео"],
        .album: ["album", "single", "ep", "ألبوم", "álbum", "앨범", "альбом", "albüm"],
        .audiobook: [
            "audiobook", "كتاب صوتي", "hörbuch", "audiolibro", "livre audio", "buku audio",
            "오디오북", "luisterboek", "аудиокнига", "ljudbok", "sesli kitap", "аудіокнига",
        ],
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

    init?(label: String) {
        let normalized = label.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard let kind = Self.labels.first(where: { $0.value.contains(normalized) })?.key else { return nil }
        self = kind
    }

    init?(browseId: String, pageType: String?, contentKind: SearchContentKind?) {
        let byPageType: [String: SearchContentKind] = [
            "MUSIC_PAGE_TYPE_ALBUM": .album,
            "MUSIC_PAGE_TYPE_AUDIOBOOK": .audiobook,
            "MUSIC_PAGE_TYPE_ARTIST": .artist,
            "MUSIC_PAGE_TYPE_LIBRARY_ARTIST": .artist,
            "MUSIC_PAGE_TYPE_USER_CHANNEL": .profile,
            "MUSIC_PAGE_TYPE_PLAYLIST": .playlist,
            "MUSIC_PAGE_TYPE_PODCAST_SHOW_DETAIL_PAGE": .podcastShow,
        ]
        if let kind = pageType.flatMap({ byPageType[$0] }) {
            self = kind
        } else if browseId.hasPrefix("MPSPP") {
            self = .podcastShow
        } else if browseId.hasPrefix("MPED") || contentKind == .podcastEpisode {
            self = .podcastEpisode
        } else if browseId.hasPrefix("MPRE") || browseId.hasPrefix("OLAK") {
            self = contentKind == .audiobook ? .audiobook : .album
        } else if Self.isPlaylistId(browseId) {
            self = .playlist
        } else if Artist.isNavigableId(browseId) {
            self = contentKind == .profile ? .profile : .artist
        } else {
            return nil
        }
    }

    static func isPlaylistId(_ id: String) -> Bool {
        ["VL", "PL", "VM", "RD"].contains(where: id.hasPrefix)
    }
}
