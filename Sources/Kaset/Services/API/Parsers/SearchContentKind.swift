import Foundation

enum SearchContentKind {
    case song
    case video
    case album
    case artist
    case profile
    case playlist
    case podcastShow
    case podcastEpisode

    private static let labels: [SearchContentKind: Set<String>] = [
        .song: ["song", "أغنية", "titel", "canción", "morceau", "lagu", "brano", "노래", "nummer", "utwór", "música", "трек", "låt", "şarkı", "пісня"],
        .video: ["video", "فيديو", "vídeo", "vidéo", "동영상", "wideo", "видео", "відео"],
        .album: Album.Kind.allLabels,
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
}
