import Foundation

indirect enum JSON: Equatable, Sendable {
    case object([String: JSON])
    case array([JSON])
    case string(String)
    case number(Double)
    case bool(Bool)
    case null

    init(data: Data) throws {
        try self.init(any: JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]))
    }

    init(any value: Any) {
        switch value {
        case let object as [String: Any]: self = .object(object.mapValues(JSON.init(any:)))
        case let array as [Any]: self = .array(array.map(JSON.init(any:)))
        case let string as String: self = .string(string)
        case let number as NSNumber:
            self = CFGetTypeID(number) == CFBooleanGetTypeID() ? .bool(number.boolValue) : .number(number.doubleValue)
        default: self = .null
        }
    }

    subscript(path: String...) -> JSON {
        path.reduce(self) { node, key in node.object[key] ?? .null }
    }

    subscript(index: Int) -> JSON {
        self.array.indices.contains(index) ? self.array[index] : .null
    }

    var object: [String: JSON] {
        guard case let .object(object) = self else { return [:] }
        return object
    }

    var array: [JSON] {
        guard case let .array(array) = self else { return [] }
        return array
    }

    var string: String? {
        guard case let .string(string) = self else { return nil }
        return string
    }

    var nonEmptyString: String? {
        self.string.flatMap { $0.isEmpty ? nil : $0 }
    }

    var int: Int? {
        switch self {
        case let .number(number): Int(exactly: number)
        case let .string(string): Int(string)
        default: nil
        }
    }

    var bool: Bool? {
        guard case let .bool(bool) = self else { return nil }
        return bool
    }

    var text: String? {
        if let string = self.string ?? self["simpleText"].string ?? self["content"].string {
            return string.isEmpty ? nil : string
        }
        let runs = self["runs"].array.compactMap { $0["text"].string }.joined()
        return runs.isEmpty ? nil : runs
    }

    var exists: Bool {
        self != .null
    }

    var kind: String {
        switch self {
        case .object: "object"
        case .array: "array"
        case .string: "string"
        case .null: "null"
        case .number, .bool: "scalar"
        }
    }

    var any: Any {
        switch self {
        case let .object(object): object.mapValues(\.any)
        case let .array(array): array.map(\.any)
        case let .string(string): string
        case let .number(number): number
        case let .bool(bool): bool
        case .null: NSNull()
        }
    }

    var children: [(key: String?, value: JSON)] {
        switch self {
        case let .object(object): object.keys.sorted().compactMap { key in object[key].map { (key, $0) } }
        case let .array(array): array.map { (nil, $0) }
        default: []
        }
    }

    var objects: [[String: JSON]] {
        var result: [[String: JSON]] = []
        self.visit { result.append($0) }
        return result
    }

    func data(pretty: Bool = false) throws -> Data {
        let options: JSONSerialization.WritingOptions = pretty ? [.fragmentsAllowed, .sortedKeys, .prettyPrinted] : [.fragmentsAllowed, .sortedKeys]
        return try JSONSerialization.data(withJSONObject: self.any, options: options)
    }

    func values(_ key: String) -> [JSON] {
        self.objects.compactMap { $0[key] }
    }

    func first(_ key: String) -> JSON? {
        self.values(key).first
    }

    private func visit(_ body: ([String: JSON]) -> Void) {
        if case let .object(object) = self {
            body(object)
        }
        for child in self.children {
            child.value.visit(body)
        }
    }
}

extension JSON: ExpressibleByDictionaryLiteral, ExpressibleByArrayLiteral, ExpressibleByStringLiteral,
    ExpressibleByIntegerLiteral, ExpressibleByBooleanLiteral
{
    init(dictionaryLiteral elements: (String, JSON)...) {
        self = .object(Dictionary(elements) { _, last in last })
    }

    init(arrayLiteral elements: JSON...) {
        self = .array(elements)
    }

    init(stringLiteral value: String) {
        self = .string(value)
    }

    init(integerLiteral value: Int) {
        self = .number(Double(value))
    }

    init(booleanLiteral value: Bool) {
        self = .bool(value)
    }
}
