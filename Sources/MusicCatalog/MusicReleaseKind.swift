import Foundation

public enum MusicReleaseKind: String, Codable, Hashable, Sendable {
    case album
    case single
    case ep
    case audiobook

    private static let labels: [MusicReleaseKind: Set<String>] = [
        .album: ["album", "ألبوم", "álbum", "アルバム", "앨범", "альбом", "albüm", "专辑", "專輯"],
        .single: [
            "single", "أغنية منفردة", "sencillo", "singolo", "シングル", "싱글", "singiel", "сингл", "singel", "tekli", "单曲", "單曲",
        ],
        .ep: ["ep"],
        .audiobook: [
            "audiobook", "كتاب صوتي", "hörbuch", "audiolibro", "livre audio", "buku audio", "오디오북",
            "luisterboek", "аудиокнига", "ljudbok", "sesli kitap", "аудіокнига",
        ],
    ]

    public init?(label: String) {
        let normalized = label.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard let kind = Self.labels.first(where: { $0.value.contains(normalized) })?.key else { return nil }
        self = kind
    }

    public init?(pageType: String?, labels: [String]) {
        if pageType == "MUSIC_PAGE_TYPE_AUDIOBOOK" {
            self = .audiobook
        } else if let kind = labels.lazy.compactMap(MusicReleaseKind.init(label:)).first {
            self = kind
        } else {
            return nil
        }
    }
}
