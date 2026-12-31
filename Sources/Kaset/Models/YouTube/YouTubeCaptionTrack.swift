import Foundation

struct YouTubeCaptionTrack: Identifiable, Hashable {
    let languageCode: String
    let displayName: String

    var id: String {
        self.languageCode
    }
}
