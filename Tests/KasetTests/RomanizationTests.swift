import Foundation
import Testing
@testable import Kaset

@Suite(.tags(.model))
@MainActor
struct RomanizationTests {
    @Test(
        "Detects the script language",
        arguments: [
            ("こんにちは", "ja"), ("コンニチワ", "ja"), ("東京", "ja"), ("日本語の", "ja"), ("안녕하세요", "ko"),
            ("你好世界", "zh"), ("谢谢", "zh"), ("สวัสดี", "th"), ("নমস্কার", "bn"), ("नमस्ते", "hi"),
            ("Hello world", nil), ("café résumé", nil), ("", nil),
        ] as [(String, String?)]
    )
    func language(text: String, language: String?) {
        #expect(Romanizer.language(of: text) == language)
    }

    @Test(
        "Romanizes Hangul syllables and keeps other characters",
        arguments: [("가", "ga"), ("한", "han"), ("방", "bang"), ("안녕", "annyeong"), ("hey 안녕", "hey annyeong"), ("국".decomposedStringWithCanonicalMapping, "guk")]
    )
    func korean(text: String, expected: String) {
        #expect(Romanizer.romanize(text) == expected)
    }

    @Test("Leaves Latin text alone")
    func latin() {
        #expect(Romanizer.romanize("Hello world") == nil)
        #expect(Romanizer.romanize("") == nil)
    }

    @Test("Transcribes tokenized scripts")
    func tokenizedScripts() throws {
        let japanese = try #require(Romanizer.romanize("Kissして"))
        #expect(japanese.contains("Kiss") && !japanese.contains("kisu"))
        let thai = try #require(Romanizer.romanize("สวัสดีครับ"))
        #expect(!thai.isEmpty && Romanizer.language(of: thai) == nil)
        let bengali = try #require(Romanizer.romanize("বাংলা"))
        #expect(Romanizer.romanize("বাংলা ก")?.contains(bengali) == true)
        #expect(Romanizer.romanize("নমস্কার❤️")?.contains("❤️") == true)
        #expect(Romanizer.romanize("안녕하세요").map { Romanizer.language(of: $0) == nil } == true)
    }
}
