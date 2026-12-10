import SwiftUI

struct ProgressLabel: View {
    let isWorking: Bool
    let title: String

    var body: some View {
        HStack(spacing: 6) {
            if self.isWorking {
                ProgressView().controlSize(.small)
            }
            Text(self.title)
        }
    }
}
