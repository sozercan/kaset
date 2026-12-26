import SwiftUI

struct YouTubeAskMarkdownView: View {
    @Environment(\.mainWindowScale) private var scale
    let markdown: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(YouTubeAskMarkdown.blocks(from: self.markdown).enumerated()), id: \.offset) { _, block in
                self.blockView(block)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .textSelection(.enabled)
    }

    @ViewBuilder
    private func blockView(_ block: YouTubeAskMarkdown.Block) -> some View {
        switch block {
        case let .heading(level, text):
            Text(YouTubeAskMarkdown.inlineAttributedString(text))
                .font(self.headingFont(level: level))
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        case let .paragraph(text):
            self.markdownText(text)
        case let .unorderedList(items):
            self.unorderedList(items)
        case let .orderedList(items):
            self.orderedList(items)
        case let .blockQuote(text):
            HStack(alignment: .top, spacing: 9) {
                Rectangle()
                    .fill(.secondary.opacity(0.45))
                    .frame(width: 3)
                self.markdownText(text)
                    .foregroundStyle(.secondary)
            }
        case let .codeBlock(code):
            ScrollView(.horizontal) {
                Text(verbatim: code)
                    .windowFont(.caption)
                    .fontDesign(.monospaced)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .padding(10)
            .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 8))
        case .thematicBreak:
            Divider()
        }
    }

    private func unorderedList(_ items: [String]) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(verbatim: "•")
                        .foregroundStyle(.secondary)
                    self.markdownText(item)
                }
            }
        }
    }

    private func orderedList(_ items: [YouTubeAskMarkdown.OrderedListItem]) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(verbatim: "\(item.number).")
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                    self.markdownText(item.text)
                }
            }
        }
    }

    private func markdownText(_ text: String) -> some View {
        Text(YouTubeAskMarkdown.inlineAttributedString(text))
            .windowFont(.callout)
            .lineSpacing(2)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func headingFont(level: Int) -> Font {
        switch level {
        case 1:
            self.scale.font(.title3, weight: .bold)
        case 2:
            self.scale.font(.headline, weight: .bold)
        default:
            self.scale.font(.callout, weight: .semibold)
        }
    }
}
