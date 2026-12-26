import SwiftUI

struct YouTubeAskSuggestionsView: View {
    let viewModel: YouTubeAskViewModel
    var focusedControl: FocusState<YouTubeAskPanelView.FocusTarget?>.Binding

    var body: some View {
        YouTubeAskSuggestionFlowLayout(horizontalSpacing: 8, verticalSpacing: 8) {
            ForEach(Array(self.viewModel.suggestions.enumerated()), id: \.element.id) { index, suggestion in
                Button {
                    self.viewModel.selectSuggestion(id: suggestion.id)
                } label: {
                    Text(verbatim: suggestion.text)
                        .windowFont(.caption, weight: .medium)
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(.quaternary, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .disabled(self.viewModel.isBusy)
                .focused(self.focusedControl, equals: .suggestion(suggestion.id))
                .id(YouTubeAskPanelView.ScrollTarget.suggestion(suggestion.id))
                .accessibilityIdentifier(AccessibilityID.YouTubeContent.askSuggestion(index: index))
            }
        }
    }
}
