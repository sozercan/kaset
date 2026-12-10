import Foundation

enum YouTubeAskMarkdown {
    struct OrderedListItem: Equatable {
        let number: Int
        let text: String
    }

    enum Block: Equatable {
        case heading(level: Int, text: String)
        case paragraph(String)
        case unorderedList([String])
        case orderedList([OrderedListItem])
        case blockQuote(String)
        case codeBlock(String)
        case thematicBreak
    }

    static let truncationIndicator = "…"

    static func blocks(from markdown: String) -> [Block] {
        var parser = BlockParser(markdown: markdown)
        return parser.parse()
    }

    static func inlineAttributedString(_ markdown: String) -> AttributedString {
        var attributed = (try? AttributedString(
            markdown: markdown,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        )) ?? AttributedString(markdown)

        attributed.link = nil
        return attributed
    }

    static func plainText(from markdown: String, wasTruncated: Bool = false) -> String {
        let plainText = self.blocks(from: markdown).map { block in
            switch block {
            case let .heading(_, text), let .paragraph(text), let .blockQuote(text):
                String(self.inlineAttributedString(text).characters)
            case let .unorderedList(items):
                items.map { String(self.inlineAttributedString($0).characters) }
                    .joined(separator: ". ")
            case let .orderedList(items):
                items.map { item in
                    "\(item.number). \(String(self.inlineAttributedString(item.text).characters))"
                }
                .joined(separator: "\n")
            case let .codeBlock(code):
                code
            case .thematicBreak:
                ""
            }
        }
        .filter { !$0.isEmpty }
        .joined(separator: "\n")
        return wasTruncated ? plainText + self.truncationIndicator : plainText
    }

    private struct BlockParser {
        let lines: [String]
        var index = 0
        var blocks: [Block] = []
        var paragraphLines: [String] = []

        init(markdown: String) {
            self.lines = markdown
                .replacingOccurrences(of: "\r\n", with: "\n")
                .replacingOccurrences(of: "\r", with: "\n")
                .components(separatedBy: "\n")
        }

        mutating func parse() -> [Block] {
            while self.index < self.lines.count {
                let trimmed = self.trimmedLine(at: self.index)
                if trimmed.isEmpty {
                    self.flushParagraph()
                    self.index += 1
                } else if let block = self.parseBlock(startingWith: trimmed) {
                    self.flushParagraph()
                    self.blocks.append(block)
                } else {
                    self.paragraphLines.append(trimmed)
                    self.index += 1
                }
            }
            self.flushParagraph()
            return self.blocks
        }

        private mutating func parseBlock(startingWith trimmed: String) -> Block? {
            if trimmed.hasPrefix("```") {
                return self.codeBlock()
            }
            if let heading = Self.heading(from: trimmed) {
                self.index += 1
                return .heading(level: heading.level, text: heading.text)
            }
            if Self.isThematicBreak(trimmed) {
                self.index += 1
                return .thematicBreak
            }
            if Self.unorderedListItem(from: trimmed) != nil {
                return .unorderedList(self.consumeLines(Self.unorderedListItem))
            }
            if Self.orderedListItem(from: trimmed) != nil {
                return .orderedList(self.consumeLines(Self.orderedListItem))
            }
            if Self.quotedText(from: trimmed) != nil {
                return .blockQuote(self.consumeLines(Self.quotedText).joined(separator: " "))
            }
            return nil
        }

        private mutating func codeBlock() -> Block {
            self.index += 1
            var codeLines: [String] = []
            while self.index < self.lines.count, !self.trimmedLine(at: self.index).hasPrefix("```") {
                codeLines.append(self.lines[self.index])
                self.index += 1
            }
            if self.index < self.lines.count {
                self.index += 1
            }
            return .codeBlock(codeLines.joined(separator: "\n"))
        }

        private mutating func consumeLines<Item>(_ item: (String) -> Item?) -> [Item] {
            var items: [Item] = []
            while self.index < self.lines.count, let next = item(self.trimmedLine(at: self.index)) {
                items.append(next)
                self.index += 1
            }
            return items
        }

        private mutating func flushParagraph() {
            guard !self.paragraphLines.isEmpty else { return }
            self.blocks.append(.paragraph(self.paragraphLines.joined(separator: " ")))
            self.paragraphLines.removeAll(keepingCapacity: true)
        }

        private func trimmedLine(at index: Int) -> String {
            self.lines[index].trimmingCharacters(in: .whitespacesAndNewlines)
        }

        private static func heading(from line: String) -> (level: Int, text: String)? {
            let prefix = line.prefix { $0 == "#" }
            guard (1 ... 6).contains(prefix.count),
                  line.dropFirst(prefix.count).first == " "
            else {
                return nil
            }
            let text = String(line.dropFirst(prefix.count + 1))
            return text.isEmpty ? nil : (prefix.count, text)
        }

        private static func unorderedListItem(from line: String) -> String? {
            guard line.hasPrefix("- ") || line.hasPrefix("* ") || line.hasPrefix("+ ") else {
                return nil
            }
            let text = String(line.dropFirst(2))
            return text.isEmpty ? nil : text
        }

        private static func orderedListItem(from line: String) -> OrderedListItem? {
            guard let marker = line.range(of: #"^\d+\.\s+"#, options: .regularExpression),
                  let number = Int(line[..<marker.upperBound].prefix(while: \.isNumber))
            else {
                return nil
            }
            let text = String(line[marker.upperBound...])
            return text.isEmpty ? nil : OrderedListItem(number: number, text: text)
        }

        private static func quotedText(from line: String) -> String? {
            line.hasPrefix("> ") ? String(line.dropFirst(2)) : nil
        }

        private static func isThematicBreak(_ line: String) -> Bool {
            let stripped = line.replacingOccurrences(of: " ", with: "")
            guard stripped.count >= 3, let first = stripped.first,
                  first == "-" || first == "*" || first == "_"
            else {
                return false
            }
            return stripped.allSatisfy { $0 == first }
        }
    }
}
