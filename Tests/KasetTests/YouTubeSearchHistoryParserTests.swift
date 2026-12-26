import Foundation
import Testing
@testable import Kaset

@Suite("YouTubeSearchHistoryParser", .tags(.parser))
struct YouTubeSearchHistoryParserTests {
    @Test("Keeps personal history entries and drops generic suggestions")
    func parsesPersonalHistory() throws {
        let body = """
        window.google.ac.h(["",[["first query",35,[39,362]],\
        ["second query",35,[39,362],{"zai":"//i.ytimg.com/vi/mock/hq.jpg","zaj":320,"zak":180,"zal":"mock"}],\
        ["trending thing",0,[433,131,362]],\
        ["Second Query",35,[631,39,362]],\
        ["older query",35,[631,39,362]]],{"j":"0","k":1}])
        """

        let queries = try YouTubeSearchHistoryParser.queries(fromSuggestResponse: Data(body.utf8))

        #expect(queries.map(\.text) == ["first query", "second query", "older query"])
    }

    @Test("Unexpected bodies are rejected, unlike an empty history")
    func handlesUnexpectedBodies() throws {
        #expect(throws: YTMusicError.self) { try YouTubeSearchHistoryParser.queries(fromSuggestResponse: Data()) }
        #expect(throws: YTMusicError.self) { try YouTubeSearchHistoryParser.queries(fromSuggestResponse: Data("<html></html>".utf8)) }
        #expect(throws: YTMusicError.self) { try YouTubeSearchHistoryParser.queries(fromSuggestResponse: Data(#"window.google.ac.h({"k":1})"#.utf8)) }
        let empty = #"window.google.ac.h(["",[],{"k":1}])"#
        #expect(try YouTubeSearchHistoryParser.queries(fromSuggestResponse: Data(empty.utf8)) == [])
        #expect(try YouTubeSearchHistoryParser.queries(fromSuggestResponse: Data("\(empty);\n".utf8)) == [])
        let garbled = #"not JSONP! (["",[]]) trailing garbage"#
        #expect(throws: YTMusicError.self) { try YouTubeSearchHistoryParser.queries(fromSuggestResponse: Data(garbled.utf8)) }
        #expect(throws: YTMusicError.self) { try YouTubeSearchHistoryParser.queries(fromSuggestResponse: Data(#"(["",[]])"#.utf8)) }
        #expect(throws: YTMusicError.self) { try YouTubeSearchHistoryParser.queries(fromSuggestResponse: Data(#"window.google.ac.h(["",[]]) x"#.utf8)) }
    }

    @Test("Extracts the suggest token from the page's ytcfg")
    func extractsSuggestToken() {
        let html = #"<script>ytcfg.set({"SBOX_SETTINGS":{"HAS_ON_SCREEN_KEYBOARD":false,"PSUGGEST_TOKEN":"mock-Token_123","REQUEST_DOMAIN":"us"}});</script>"#
        #expect(YouTubeSearchHistoryParser.suggestToken(fromHTML: html) == "mock-Token_123")
    }

    @Test("Rejects missing or malformed suggest tokens")
    func rejectsBadTokens() {
        #expect(YouTubeSearchHistoryParser.suggestToken(fromHTML: "<html>consent</html>") == nil)
        #expect(YouTubeSearchHistoryParser.suggestToken(fromHTML: #""PSUGGEST_TOKEN":"""#) == nil)
        #expect(YouTubeSearchHistoryParser.suggestToken(fromHTML: #""PSUGGEST_TOKEN":"bad token&x""#) == nil)
    }
}
