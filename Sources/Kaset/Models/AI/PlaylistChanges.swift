import Foundation
import FoundationModels

@available(macOS 26.0, *)
@Generable
struct PlaylistChanges {
    @Guide(description: "List of video IDs (not titles) to remove from the playlist. Empty if no removals.")
    let removals: [String]

    @Guide(description: "Reordered list of all video IDs. Empty unless reordering is requested.")
    let reorderedIds: [String]

    @Guide(description: "A brief, friendly explanation of the suggested changes (1-2 sentences).")
    let reasoning: String

    func normalized(forOriginalTrackIds originalTrackIds: [String]) -> Self {
        Self(
            removals: self.removals,
            reorderedIds: self.reorderedIds == originalTrackIds ? [] : self.reorderedIds,
            reasoning: self.reasoning
        )
    }
}
