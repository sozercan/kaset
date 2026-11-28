import Foundation

struct YouTubeFeedbackAction: Hashable {
    enum Kind: Hashable {
        case notInterested
        case dontRecommendChannel
    }

    let kind: Kind
    let title: String
    let feedbackToken: String
    let undoToken: String?
    let confirmationText: String?
    let undoTitle: String?

    var systemImage: String {
        switch self.kind {
        case .notInterested:
            "eye.slash"
        case .dontRecommendChannel:
            "person.crop.circle.badge.minus"
        }
    }
}
