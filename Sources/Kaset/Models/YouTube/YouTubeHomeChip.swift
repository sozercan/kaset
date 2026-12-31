import Foundation

struct YouTubeHomeChip: Identifiable {
    let title: String
    let continuation: String

    var id: String {
        self.title
    }
}
