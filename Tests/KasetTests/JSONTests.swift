import Foundation
import Testing
@testable import Kaset

struct JSONTests {
    private let json: JSON = [
        "title": ["runs": [["text": "Hello, "], ["text": "world"]]],
        "count": 3,
        "flag": true,
        "items": [["videoId": "a"], ["nested": ["videoId": "b"]]],
    ]

    @Test
    func pathLookupReturnsNullForMissingKeys() {
        #expect(self.json["title", "runs"][1]["text"].string == "world")
        #expect(self.json["missing", "deeper"][3] == .null)
        #expect(!self.json["missing"].exists)
    }

    @Test
    func scalarAccessorsDistinguishBoolsFromNumbers() throws {
        let decoded = try JSON(data: Data(#"{"n": 1, "b": true}"#.utf8))
        #expect(decoded["n"].int == 1)
        #expect(decoded["n"].bool == nil)
        #expect(decoded["b"].bool == true)
        #expect(decoded["b"].int == nil)
    }

    @Test(arguments: [
        JSON.number(.nan), .number(.infinity), .number(1e400), .number(-1e19), .string("nan"), .string("inf"), .string("1e400"),
        .string("99999999999999999999"),
    ])
    func intRejectsNonFiniteAndOutOfRangeNumbers(value: JSON) {
        #expect(value.int == nil)
    }

    @Test
    func intTruncatesFiniteNumbers() {
        #expect(JSON.number(3.9).int == 3)
        #expect(JSON.string("-2.5").int == -2)
    }

    @Test
    func recursiveSearchVisitsSiblingKeysInSortedOrder() {
        let json: JSON = ["zeta": ["token": "z"], "alpha": ["token": "a"], "mid": [["token": "m"]]]
        #expect(json.first("token")?.string == "a")
        #expect(json.all("token").compactMap(\.string) == ["a", "m", "z"])
    }

    @Test
    func recursiveSearchKeepsDirectMatchesBeforeDescendantsAndIncludesNulls() {
        let nested: JSON = ["token": "child"]
        let json: JSON = ["alpha": [["token": .null], ["token": "first"]], "token": nested, "zeta": ["token": "last"]]
        #expect(json.first("token") == nested)
        #expect(json["alpha"].first("token") == .null)
        #expect(json.all("token") == [nested, .null, "first", "child", "last"])
        let missing = json.first("missing")
        #expect(missing == nil)
        #expect(json.all("missing").isEmpty)
    }

    @Test
    func textJoinsRunsAndPrefersSimpleText() {
        #expect(self.json["title"].text == "Hello, world")
        #expect((["simpleText": "Plain"] as JSON).text == "Plain")
        #expect(self.json["count"].text == nil)
    }

    @Test
    func recursiveSearchFindsNestedKeys() {
        #expect(Set(self.json.all("videoId").compactMap(\.string)) == ["a", "b"])
        #expect(self.json["items"][1].first("videoId")?.string == "b")
    }

    @Test
    func roundTripsThroughData() throws {
        #expect(try JSON(data: self.json.data()) == self.json)
    }
}
