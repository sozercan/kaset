import Foundation

struct Album: Identifiable, Codable, Hashable {
    let id: String
    let title: String
    let artists: [Artist]?
    let thumbnailURL: URL?
    let year: String?
    let trackCount: Int?
    var libraryTargetId: String?

    var artistsDisplay: String {
        self.artists?.map(\.name).joined(separator: ", ") ?? ""
    }

    var hasNavigableId: Bool {
        !self.id.contains("-") && (self.id.hasPrefix("MPRE") || self.id.hasPrefix("OLAK"))
    }
}
