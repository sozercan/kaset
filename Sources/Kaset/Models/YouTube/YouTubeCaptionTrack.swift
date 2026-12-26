import Foundation

struct YouTubeCaptionTrack: Identifiable, Hashable {
    let vssId: String?
    let languageCode: String
    let displayName: String

    var id: String {
        self.vssId ?? self.languageCode
    }
}

extension YouTubeCaptionTrack {
    init?(json: JSON) {
        guard let languageCode = json["languageCode"].string, !languageCode.isEmpty else { return nil }
        let vssId = json["vssId"].string.flatMap { $0.isEmpty ? nil : $0 }
        self.init(vssId: vssId, languageCode: languageCode, displayName: json["name"].string ?? languageCode)
    }

    func isSameTrack(as other: Self) -> Bool {
        guard let vssId, let otherId = other.vssId else { return self.languageCode == other.languageCode }
        return vssId == otherId
    }
}
