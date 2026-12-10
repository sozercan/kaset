import Foundation
import SwiftUI
import Testing
@testable import Kaset

@Suite(.tags(.model))
struct ExtensionsTests {
    @Test("Safe subscript returns elements in bounds and nil outside")
    func safeSubscript() {
        let array = [1, 2, 3]
        #expect(array[safe: 0] == 1 && array[safe: 2] == 3)
        #expect(array[safe: 3] == nil && array[safe: -1] == nil && [Int]()[safe: 0] == nil)
    }

    @Test("Durations format as m:ss or h:mm:ss and truncate fractions", arguments: [
        (0.0, "0:00"), (59.0, "0:59"), (65.9, "1:05"), (3599.0, "59:59"), (3661.0, "1:01:01"), (36000.0, "10:00:00"),
    ])
    func formattedDuration(seconds: TimeInterval, expected: String) {
        #expect(seconds.formattedDuration == expected)
    }

    @Test("Small YouTube thumbnails upgrade to 226px and other URLs are unchanged", arguments: [
        ("https://i.ytimg.com/vi/abc/w60-h60-l90-rj", "https://i.ytimg.com/vi/abc/w226-h226-l90-rj"),
        ("https://lh3.googleusercontent.com/abc=w120-h120-l90-rj", "https://lh3.googleusercontent.com/abc=w226-h226-l90-rj"),
        ("https://i.ytimg.com/vi/abc/w400-h400-l90-rj", "https://i.ytimg.com/vi/abc/w400-h400-l90-rj"),
        ("https://example.com/w60-h60.jpg", "https://example.com/w60-h60.jpg"),
    ])
    func highQualityThumbnail(input: String, expected: String) {
        #expect(URL(string: input)?.highQualityThumbnailURL?.absoluteString == expected)
    }

    @Test("Hex colors parse 6 and 8 digit values and reject others", arguments: [
        ("#FF0000", true), ("80FF0000", true), ("FFF", false), ("zzzzzz", false),
    ])
    func hexColor(hex: String, valid: Bool) {
        #expect((Color(hex: hex) != nil) == valid)
    }
}
