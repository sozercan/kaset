import SwiftUI

struct YouTubeEmptyState: View {
    let title: String
    let systemImage: String
    var description: Text?

    var body: some View {
        ContentUnavailableView {
            Label(self.title, systemImage: self.systemImage)
        } description: {
            if let description {
                description
            }
        }
    }
}
