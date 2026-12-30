import SwiftUI

struct YouTubeAskConversationView: View {
    let viewModel: YouTubeAskViewModel
    var focusedControl: FocusState<YouTubeAskPanelView.FocusTarget?>.Binding

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !self.viewModel.messages.isEmpty {
                self.transcript
            }

            self.status

            if !self.viewModel.suggestions.isEmpty, !self.viewModel.requiresNewChat {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Try asking:")
                        .windowFont(.caption)
                        .foregroundStyle(.tertiary)

                    YouTubeAskSuggestionsView(viewModel: self.viewModel, focusedControl: self.focusedControl)
                }
            }

            if self.viewModel.canStartNewChat {
                self.newChatButton
            }
        }
    }

    private var transcript: some View {
        LazyVStack(alignment: .leading, spacing: 10) {
            ForEach(self.viewModel.messages) { message in
                YouTubeAskMessageView(message: message)
                    .id(YouTubeAskPanelView.ScrollTarget.message(message.id))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityIdentifier(AccessibilityID.YouTubeContent.askTranscript)
    }

    @ViewBuilder
    private var status: some View {
        if let error = self.viewModel.presentationError {
            Label(YouTubeAskAccessibilityCopy.errorText(for: error), systemImage: "exclamationmark.triangle")
                .windowFont(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier(AccessibilityID.YouTubeContent.askStatus)
                .id(YouTubeAskPanelView.ScrollTarget.status)
        } else if self.viewModel.activity != .idle {
            HStack(spacing: 8) {
                ProgressView()
                    .controlSize(.small)
                Text(self.activityText)
                    .windowFont(.caption)
                    .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier(AccessibilityID.YouTubeContent.askStatus)
            .id(YouTubeAskPanelView.ScrollTarget.status)
        }
    }

    private var newChatButton: some View {
        Button {
            self.viewModel.startNewChat()
        } label: {
            Label(String(localized: "New Chat"), systemImage: "arrow.clockwise")
                .windowFont(size: 12, weight: .semibold)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 7)
        }
        .buttonStyle(.bordered)
        .disabled(self.viewModel.isBusy)
        .focused(self.focusedControl, equals: .newChat)
        .id(YouTubeAskPanelView.ScrollTarget.newChat)
        .accessibilityIdentifier(AccessibilityID.YouTubeContent.askNewChat)
    }

    private var activityText: String {
        switch self.viewModel.activity {
        case .idle:
            ""
        case .preparing:
            String(localized: "Preparing Ask Gemini…")
        case .sending:
            String(localized: "Sending…")
        }
    }
}
