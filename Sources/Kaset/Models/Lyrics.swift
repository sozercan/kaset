import Foundation

struct Lyrics: Equatable {
    let text: String

    let source: String?

    var isAvailable: Bool {
        !self.text.isEmpty
    }

    static let unavailable = Lyrics(text: "", source: nil)
}
