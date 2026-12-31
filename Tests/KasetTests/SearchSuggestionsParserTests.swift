import Foundation
import Testing
@testable import Kaset

@Suite(.tags(.parser))
struct SearchSuggestionsParserTests {
    private static func suggestion(_ runs: [String], history: Bool = false) -> JSON {
        let renderer: JSON = ["suggestion": ["runs": .array(runs.map { ["text": .string($0)] })]]
        return [history ? "historySuggestionRenderer" : "searchSuggestionRenderer": renderer]
    }

    private static func response(_ sections: [[JSON]]) -> JSON {
        ["contents": .array(sections.map { ["searchSuggestionsSectionRenderer": ["contents": .array($0)]] })]
    }

    @Test("Suggestions join runs, include history, skip empty or unknown rows and dedupe across sections")
    func parse() {
        let data = Self.response([
            [
                Self.suggestion(["taylor", " swift"], history: true),
                Self.suggestion([]),
                ["unknownRenderer": ["suggestion": ["runs": [["text": "ignored"]]]]],
                Self.suggestion(["taylor swift anti hero"]),
            ],
            [Self.suggestion(["taylor swift"]), Self.suggestion(["shake it off"])],
        ])

        #expect(SearchSuggestionsParser.parse(data).map(\.query) == ["taylor swift", "taylor swift anti hero", "shake it off"])
        #expect(SearchSuggestionsParser.parse([:]).isEmpty)
        #expect(SearchSuggestionsParser.parse(["contents": []]).isEmpty)
    }
}
