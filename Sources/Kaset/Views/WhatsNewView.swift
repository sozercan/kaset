import AppKit
import SwiftUI

struct WhatsNewView: View {
    @Environment(\.colorScheme) private var colorScheme

    let whatsNew: WhatsNew
    let onDismiss: () -> Void

    private var tint: Double {
        self.colorScheme == .dark ? 0.18 : 0.10
    }

    var body: some View {
        VStack(spacing: 24) {
            VStack(spacing: 18) {
                CassetteIcon(size: 52)
                    .foregroundStyle(.tint)
                    .frame(width: 88, height: 88)
                    .background(Color.accentColor.opacity(self.tint), in: .rect(cornerRadius: 26, style: .continuous))
                Text("\(String(localized: "Version")) \(self.whatsNew.version.description)")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .compatGlass(in: .capsule)
            }
            .frame(maxWidth: .infinity)
            self.contentCard.frame(maxHeight: .infinity, alignment: .top)
            self.footer
        }
        .padding(24)
        .frame(width: 640)
        .frame(idealHeight: 620, maxHeight: 620, alignment: .top)
        .background {
            LinearGradient(
                colors: [Color.accentColor.opacity(self.colorScheme == .dark ? 0.16 : 0.08), Color(nsColor: .windowBackgroundColor), Color(nsColor: .windowBackgroundColor)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
    }

    private var contentCard: some View {
        VStack(spacing: 0) {
            Group {
                switch self.whatsNew.content {
                case .features: Label(String(localized: "Highlights"), systemImage: "sparkles.rectangle.stack.fill")
                case .releaseNotes: Label(String(localized: "Release Notes"), systemImage: "text.document")
                }
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 24)
            .padding(.top, 20)
            .padding(.bottom, 16)
            Divider().opacity(0.5)
            self.content.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Color(nsColor: .controlBackgroundColor).opacity(self.colorScheme == .dark ? 0.88 : 0.96), in: .rect(cornerRadius: 28, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(.white.opacity(self.colorScheme == .dark ? 0.08 : 0.28)) }
    }

    @ViewBuilder
    private var content: some View {
        switch self.whatsNew.content {
        case let .releaseNotes(markdown):
            ScrollView {
                MarkdownContentView(blocks: MarkdownBlock.parse(markdown))
                    .textSelection(.enabled)
                    .padding(24)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
            }
        case let .features(features):
            VStack(alignment: .leading, spacing: 14) {
                ForEach(features, id: \.self) { WhatsNewFeatureRow(feature: $0) }
            }
            .padding(24)
            .frame(maxWidth: .infinity, minHeight: 280, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    private var footer: some View {
        HStack(spacing: 16) {
            if let url = self.whatsNew.learnMoreURL {
                Button { NSWorkspace.shared.open(url) } label: {
                    Label(String(localized: "Learn more"), systemImage: "arrow.up.right").font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.tint)
            }
            Spacer(minLength: 12)
            Button(action: self.onDismiss) {
                Text(String(localized: "Continue")).font(.headline).frame(minWidth: 160)
            }
            .compatGlassProminentButton()
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
        }
        .padding(.horizontal, 4)
    }
}

enum MarkdownBlock: Equatable {
    case heading(level: Int, text: String)
    case paragraph(String)
    case list([String])
    case code(String)

    private enum Line {
        case skip
        case comment
        case heading(Int, String)
        case listItem(String)
        case fence
        case text(String)
    }

    static func parse(_ markdown: String) -> [MarkdownBlock] {
        let lines = markdown.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n").components(separatedBy: "\n")
        var blocks: [MarkdownBlock] = []
        var paragraph: [String] = []
        var index = 0
        while index < lines.count {
            let line = Self.classify(lines[index])
            index += 1
            if case let .text(text) = line {
                paragraph.append(text)
                continue
            }
            if !paragraph.isEmpty {
                blocks.append(.paragraph(paragraph.joined(separator: " ")))
                paragraph = []
            }
            if let block = Self.block(for: line, lines: lines, index: &index) {
                blocks.append(block)
            }
        }
        return paragraph.isEmpty ? blocks : blocks + [.paragraph(paragraph.joined(separator: " "))]
    }

    private static func block(for line: Line, lines: [String], index: inout Int) -> MarkdownBlock? {
        switch line {
        case .skip, .text:
            return nil
        case .comment:
            while index < lines.count, !lines[index - 1].contains("-->") {
                index += 1
            }
            return nil
        case let .heading(level, text):
            return .heading(level: level, text: text)
        case let .listItem(first):
            var items = [first]
            while index < lines.count, case let .listItem(item) = Self.classify(lines[index]) {
                items.append(item)
                index += 1
            }
            return .list(items)
        case .fence:
            let code = lines[index...].prefix { !$0.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("```") }
            index += code.count + 1
            return .code(code.joined(separator: "\n"))
        }
    }

    private static func classify(_ raw: String) -> Line {
        let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let stripped = line.replacingOccurrences(of: " ", with: "")
        if line.isEmpty || ["<br>", "<br/>", "<br />"].contains(line.lowercased())
            || (stripped.count >= 3 && ["-", "*", "_"].contains { marker in stripped.allSatisfy { $0 == marker } })
        {
            return .skip
        }
        if line.hasPrefix("<!--") {
            return .comment
        }
        if line.hasPrefix("```") {
            return .fence
        }
        if let marker = ["### ", "## ", "# "].first(where: line.hasPrefix) {
            return .heading(marker.count - 1, String(line.dropFirst(marker.count)))
        }
        if let marker = line.firstMatch(of: /^([-*+] |\d+\.\s+)/) {
            return .listItem(String(line[marker.range.upperBound...]))
        }
        return .text(line)
    }
}

private struct MarkdownContentView: View {
    let blocks: [MarkdownBlock]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(Array(self.blocks.enumerated()), id: \.offset) { _, block in
                self.view(for: block)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func view(for block: MarkdownBlock) -> some View {
        switch block {
        case let .heading(level, text):
            Text(Self.inline(text))
                .font([Font.title2.weight(.bold), .title3.weight(.bold), .headline][level - 1])
                .padding(.top, [10, 6, 2][level - 1])
                .frame(maxWidth: .infinity, alignment: .leading)
        case let .paragraph(text):
            Self.bodyText(text).frame(maxWidth: .infinity, alignment: .leading)
        case let .list(items):
            VStack(alignment: .leading, spacing: 10) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    HStack(alignment: .top, spacing: 12) {
                        Circle().fill(.secondary).frame(width: 6, height: 6).padding(.top, 8)
                        Self.bodyText(item)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        case let .code(code):
            ScrollView(.horizontal, showsIndicators: true) {
                Text(code).font(.system(.callout, design: .monospaced)).fixedSize().textSelection(.enabled)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.quaternary.opacity(0.45), in: .rect(cornerRadius: 14, style: .continuous))
        }
    }

    private static func bodyText(_ text: String) -> some View {
        Text(self.inline(text)).font(.body).lineSpacing(4).fixedSize(horizontal: false, vertical: true)
    }

    private static func inline(_ text: String) -> AttributedString {
        (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(text)
    }
}

private struct WhatsNewFeatureRow: View {
    @Environment(\.colorScheme) private var colorScheme

    let feature: WhatsNew.Feature

    var body: some View {
        HStack(alignment: .top, spacing: 18) {
            Image(systemName: self.feature.icon)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.tint)
                .frame(width: 52, height: 52)
                .background(Color.accentColor.opacity(self.colorScheme == .dark ? 0.18 : 0.10), in: .rect(cornerRadius: 16, style: .continuous))
            VStack(alignment: .leading, spacing: 6) {
                Text(self.feature.title).font(.headline).fixedSize(horizontal: false, vertical: true)
                Text(self.feature.subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .controlBackgroundColor).opacity(self.colorScheme == .dark ? 0.72 : 0.82), in: .rect(cornerRadius: 22, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(.white.opacity(self.colorScheme == .dark ? 0.05 : 0.18)) }
    }
}
