import SwiftUI

struct YouTubeAskMessageView: View {
    let message: YouTubeAskMessage

    var body: some View {
        switch self.message.role {
        case .user:
            Text(verbatim: self.message.text)
                .windowFont(.callout, weight: .medium)
                .foregroundStyle(.primary)
                .multilineTextAlignment(.leading)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(Color.accentColor.opacity(0.12), in: .rect(cornerRadius: 10))
                .frame(maxWidth: .infinity, alignment: .trailing)
                .accessibilityLabel(
                    String(
                        localized: "You asked: \(self.message.text)",
                        comment: "VoiceOver label for a user turn in the YouTube Ask Gemini transcript"
                    )
                )
        case .assistant:
            self.assistantResponse
        }
    }

    private var assistantResponse: some View {
        VStack(alignment: .leading, spacing: 2) {
            YouTubeAskMarkdownView(markdown: self.message.text)

            if self.message.wasTruncated {
                Text(verbatim: YouTubeAskMarkdown.truncationIndicator)
                    .windowFont(.callout)
                    .accessibilityHidden(true)
            }
        }
        .foregroundStyle(.primary)
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            String(
                localized: "YouTube response: \(YouTubeAskMarkdown.plainText(from: self.message.text, wasTruncated: self.message.wasTruncated))",
                comment: "VoiceOver label for an assistant turn in the YouTube Ask Gemini transcript"
            )
        )
    }
}
