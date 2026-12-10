import SwiftUI

struct YouTubeAskToolbarButton: View {
    let viewModel: YouTubeAskViewModel

    var body: some View {
        let accessibilityLabel = self.viewModel.isExpanded
            ? String(localized: "Collapse Ask Gemini")
            : String(localized: "Expand Ask Gemini")

        Button {
            self.viewModel.toggleExpanded()
        } label: {
            Image(systemName: "sparkles")
                .font(.system(size: 14))
                .foregroundStyle(.primary)
        }
        .help(accessibilityLabel)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityIdentifier(AccessibilityID.YouTubeContent.askButton)
    }
}
