import Foundation
import Testing
@testable import YouTubeAskCore

enum YouTubeAskTestFixture {
    static func data(_ name: String) throws -> Data {
        let url = try #require(Bundle.module.url(forResource: name, withExtension: "json"))
        return try Data(contentsOf: url)
    }

    static func envelope(_ name: String) throws -> YouTubeAskWireEnvelope {
        try YouTubeAskWireDecoder.decode(self.data(name))
    }

    static func value(from data: Data) throws -> YouTubeAskJSONValue {
        var budget = YouTubeAskJSONReader.Budget()
        let bytes = Array(data)
        let unmarked = bytes.starts(with: [0xEF, 0xBB, 0xBF]) ? Array(bytes.dropFirst(3)) : bytes
        return try YouTubeAskJSONReader.read(unmarked, budget: &budget)
    }
}

extension YouTubeAskJSONValue: ExpressibleByDictionaryLiteral, ExpressibleByArrayLiteral,
    ExpressibleByStringLiteral, ExpressibleByIntegerLiteral, ExpressibleByBooleanLiteral
{
    public init(dictionaryLiteral elements: (String, YouTubeAskJSONValue)...) {
        self = .object(Dictionary(elements) { _, last in last })
    }

    public init(arrayLiteral elements: YouTubeAskJSONValue...) {
        self = .array(elements)
    }

    public init(stringLiteral value: String) {
        self = .string(value)
    }

    public init(integerLiteral value: Int) {
        self = .number(Double(value))
    }

    public init(booleanLiteral value: Bool) {
        self = .bool(value)
    }

    var allKeys: Set<String> {
        switch self {
        case let .object(object):
            object.values.reduce(into: Set(object.keys)) { $0.formUnion($1.allKeys) }
        case let .array(array):
            array.reduce(into: []) { $0.formUnion($1.allKeys) }
        default:
            []
        }
    }

    func encoded() throws -> Data {
        try JSONSerialization.data(withJSONObject: self.foundationValue, options: [.fragmentsAllowed])
    }

    private var foundationValue: Any {
        switch self {
        case let .object(object): object.mapValues(\.foundationValue)
        case let .array(array): array.map(\.foundationValue)
        case let .string(string): string
        case let .number(number): number
        case let .bool(bool): bool
        case .null: NSNull()
        }
    }
}

func expectYouTubeAskError(
    _ expected: YouTubeAskCoreError,
    performing operation: () throws -> Void
) {
    do {
        try operation()
        Issue.record("Expected YouTubeAskCoreError.\(expected)")
    } catch let error as YouTubeAskCoreError {
        #expect(error == expected)
    } catch {
        Issue.record("Expected YouTubeAskCoreError, received a different error type")
    }
}
