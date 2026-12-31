import Foundation

package struct YouTubeAskSanitizedText: Equatable, Sendable {
    package let text: String
    package let wasTruncated: Bool
}

package enum YouTubeAskVisibleTextSanitizer {
    private static let rules: [(pattern: String, template: String)] = [
        (
            #"(?:\x{1B}\[|\x{9B})[^\x{40}-\x{7E}]*[\x{40}-\x{7E}]?"#
                + #"|(?:\x{1B}[PX\]^_]|[\x{90}\x{98}\x{9D}-\x{9F}])[\s\S]*?(?:\x{07}|\x{1B}\\|\z)"#
                + #"|\x{1B}[\s\S]?"#
                + #"|[\x{00}-\x{08}\x{0B}-\x{1F}\x{7F}-\x{9F}\x{061C}\x{200E}\x{200F}\x{202A}-\x{202E}\x{2066}-\x{2069}]"#,
            ""
        ),
        (#"(?i)\[([^\]\r\n]{1,500})\]\(\s*https?://[^\s)]+\s*\)"#, "$1"),
        (#"(?i)<https?://[^\s<>]+>"#, "[link omitted]"),
        (#"(?i)https?://[^\s<>()\[\]{}]+"#, "[link omitted]"),
        (#"(?i)(?<![A-Za-z0-9_])www\.[^\s<>()\[\]{}]+"#, "[link omitted]"),
    ]

    private static let expressions = Self.rules.compactMap { rule in
        (try? NSRegularExpression(pattern: rule.pattern)).map { ($0, rule.template) }
    }

    package static func sanitizeChipLabel(_ value: String) -> YouTubeAskSanitizedText? {
        guard let text = sanitize(value), text.count <= YouTubeAskLimits.maximumChipCharacters else { return nil }
        return YouTubeAskSanitizedText(text: text, wasTruncated: false)
    }

    package static func sanitizeAnswer(_ value: String) -> YouTubeAskSanitizedText? {
        guard let text = sanitize(value) else { return nil }
        let limit = YouTubeAskLimits.maximumAnswerCharacters
        return YouTubeAskSanitizedText(text: String(text.prefix(limit)), wasTruncated: text.count > limit)
    }

    private static func sanitize(_ value: String) -> String? {
        let replaced = Self.expressions.reduce(value) { text, rule in
            rule.0.stringByReplacingMatches(
                in: text,
                range: NSRange(text.startIndex..., in: text),
                withTemplate: rule.1
            )
        }
        let result = YouTubeAskOpaqueTextFilter.redacting(replaced).trimmingCharacters(in: .whitespacesAndNewlines)
        return result.isEmpty ? nil : result
    }
}
