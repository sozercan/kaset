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
