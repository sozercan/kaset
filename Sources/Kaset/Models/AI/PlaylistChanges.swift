import Foundation
import FoundationModels

@available(macOS 26.0, *)
@Generable
struct PlaylistChanges {
    @Guide(description: "Row numbers from the track list to remove from the playlist. Empty if no removals.")
    let removals: [Int]

    @Guide(description: "All row numbers in their new order. Empty unless reordering is requested.")
    let reorderedRows: [Int]

    @Guide(description: "A brief, friendly explanation of the suggested changes (1-2 sentences).")
    let reasoning: String

    var reorders: Bool {
        self.reorderedRows != self.reorderedRows.sorted()
    }

    static func entries(_ removals: [Int], in entries: [PlaylistEntry]) -> [PlaylistEntry] {
        Set(removals).filter { $0 > 0 }.sorted().compactMap { entries[safe: $0 - 1] }
    }
}
