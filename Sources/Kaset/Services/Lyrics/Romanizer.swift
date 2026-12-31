import Foundation
import NaturalLanguage

@MainActor
enum Romanizer {
    private static let hangulInitials = ["g", "kk", "n", "d", "tt", "r", "m", "b", "pp", "s", "ss", "", "j", "jj", "ch", "k", "t", "p", "h"]
    private static let hangulMedials = [
        "a", "ae", "ya", "yae", "eo", "e", "yeo", "ye", "o", "wa", "wae", "oe", "yo", "u", "wo", "we", "wi", "yu", "eu", "ui", "i",
    ]
    private static let hangulFinals = [
        "", "k", "k", "k", "n", "n", "n", "t", "l", "l", "l", "l", "l", "l", "l", "l",
        "m", "p", "p", "t", "t", "ng", "t", "t", "k", "t", "p", "t",
    ]
    private static let kana: ClosedRange<UInt32> = 0x3040 ... 0x30FF
    private static let han: ClosedRange<UInt32> = 0x4E00 ... 0x9FFF
    private static let hangul: [ClosedRange<UInt32>] = [0x1100 ... 0x11FF, 0x3130 ... 0x318F, 0xAC00 ... 0xD7AF]
    private static let tokenizedScripts: [(language: String, range: ClosedRange<UInt32>)] = [
        ("th", 0x0E00 ... 0x0E7F), ("bn", 0x0980 ... 0x09FF), ("hi", 0x0900 ... 0x097F),
    ]
    private static var cache: [String: String?] = [:]

    static func romanize(_ text: String) -> String? {
        if let cached = self.cache[text] {
            return cached
        }
        let result = self.language(of: text).flatMap { language in
            let latin = language == "ko" ? self.hangulToLatin(text) : self.transcribe(text, language: language)
            let canonical = self.canonicalize(latin)
            return canonical.isEmpty || canonical == text ? nil : canonical
        }
        self.cache[text] = .some(result)
        return result
    }

    static func language(of text: String) -> String? {
        let scalars = text.unicodeScalars.map(\.value)
        let hasHan = scalars.contains(where: self.han.contains)
        if scalars.contains(where: self.kana.contains) || (hasHan && self.isJapanese(text)) {
            return "ja"
        }
        if scalars.contains(where: { value in self.hangul.contains { $0.contains(value) } }) {
            return "ko"
        }
        if hasHan {
            return "zh"
        }
        return self.tokenizedScripts.first { script in scalars.contains(where: script.range.contains) }?.language
    }

    private static func isJapanese(_ text: String) -> Bool {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        return recognizer.dominantLanguage == .japanese
    }

    private static func isLatinOnly(_ text: String) -> Bool {
        let allowed: [ClosedRange<UInt32>] = [0 ... 0x024F, 0x2000 ... 0x206F, 0x20A0 ... 0x20CF, 0xFE00 ... 0xFE0F, 0xFFF0 ... 0xFFFF]
        return text.unicodeScalars.allSatisfy { scalar in allowed.contains { $0.contains(scalar.value) } }
    }

    private static func transcribe(_ text: String, language: String) -> String {
        let string = text as NSString
        let range = CFRange(location: 0, length: string.length)
        guard let tokenizer = CFStringTokenizerCreate(nil, text as CFString, range, kCFStringTokenizerUnitWord, Locale(identifier: language) as CFLocale) else {
            return text
        }
        var result = ""
        while !CFStringTokenizerAdvanceToNextToken(tokenizer).isEmpty {
            let tokenRange = CFStringTokenizerGetCurrentTokenRange(tokenizer)
            let token = string.substring(with: NSRange(location: tokenRange.location, length: tokenRange.length))
            let latin = language == "ja" && self.isLatinOnly(token)
                ? token
                : CFStringTokenizerCopyCurrentTokenAttribute(tokenizer, kCFStringTokenizerAttributeLatinTranscription) as? String
                ?? token.applyingTransform(.toLatin, reverse: false).flatMap { $0 == token ? nil : $0 }
            if let latin {
                result += result.isEmpty ? latin : " " + latin
            } else {
                result += token
            }
        }
        return result
    }

    private static func hangulToLatin(_ text: String) -> String {
        text.precomposedStringWithCanonicalMapping.unicodeScalars.map { scalar in
            guard (0xAC00 ... 0xD7A3).contains(scalar.value) else { return String(scalar) }
            let index = Int(scalar.value - 0xAC00)
            return self.hangulInitials[index / 588] + self.hangulMedials[index % 588 / 28] + self.hangulFinals[index % 28]
        }.joined()
    }

    private static func canonicalize(_ text: String) -> String {
        text.replacing(#/\s{2,}/#, with: " ")
            .replacing(" ' ", with: "'")
            .replacing(" ,", with: ",")
            .replacing(" .", with: ".")
            .replacing(#/[\u{00A0}\u{2009}\u{200A}\u{202F}]/#, with: " ")
            .trimmingCharacters(in: .whitespaces)
    }
}
