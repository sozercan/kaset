import Foundation

struct YouTubeAskJSONReader {
    struct Budget {
        var remainingNodes = YouTubeAskLimits.maximumTreeNodes
    }

    private let bytes: [UInt8]
    private var index = 0

    static func read(_ bytes: [UInt8], budget: inout Budget) throws -> YouTubeAskJSONValue {
        var reader = YouTubeAskJSONReader(bytes: bytes)
        reader.skipWhitespace()
        let value = try reader.value(depth: 0, budget: &budget)
        reader.skipWhitespace()
        guard reader.index == bytes.count else { throw YouTubeAskCoreError.malformedWireResponse }
        return value
    }

    private var current: UInt8? {
        self.index < self.bytes.count ? self.bytes[self.index] : nil
    }

    private mutating func value(depth: Int, budget: inout Budget) throws -> YouTubeAskJSONValue {
        guard depth <= YouTubeAskLimits.maximumTreeDepth, budget.remainingNodes > 0 else {
            throw YouTubeAskCoreError.structureLimitExceeded
        }
        budget.remainingNodes -= 1
        guard let byte = self.current else { throw YouTubeAskCoreError.malformedWireResponse }
        switch byte {
        case UInt8(ascii: "{"): return try self.object(depth: depth, budget: &budget)
        case UInt8(ascii: "["): return try self.array(depth: depth, budget: &budget)
        case UInt8(ascii: "\""): return try .string(self.string())
        default: return try self.scalar()
        }
    }

    private mutating func object(depth: Int, budget: inout Budget) throws -> YouTubeAskJSONValue {
        var members: [String: YouTubeAskJSONValue] = [:]
        try self.elements(closing: "}") {
            guard members.count < YouTubeAskLimits.maximumChildrenPerContainer else {
                throw YouTubeAskCoreError.structureLimitExceeded
            }
            guard $0.current == UInt8(ascii: "\"") else { throw YouTubeAskCoreError.malformedWireResponse }
            let key = try $0.string()
            guard members[key] == nil else { throw YouTubeAskCoreError.duplicateJSONKey }
            $0.skipWhitespace()
            try $0.expect(":")
            $0.skipWhitespace()
            members[key] = try $0.value(depth: depth + 1, budget: &budget)
        }
        return .object(members)
    }

    private mutating func array(depth: Int, budget: inout Budget) throws -> YouTubeAskJSONValue {
        var items: [YouTubeAskJSONValue] = []
        try self.elements(closing: "]") {
            guard items.count < YouTubeAskLimits.maximumChildrenPerContainer else {
                throw YouTubeAskCoreError.structureLimitExceeded
            }
            try items.append($0.value(depth: depth + 1, budget: &budget))
        }
        return .array(items)
    }

    private mutating func elements(closing: Unicode.Scalar, _ element: (inout Self) throws -> Void) throws {
        self.index += 1
        self.skipWhitespace()
        if self.current == UInt8(ascii: closing) {
            self.index += 1
            return
        }
        while true {
            try element(&self)
            self.skipWhitespace()
            if self.current == UInt8(ascii: closing) {
                self.index += 1
                return
            }
            try self.expect(",")
            self.skipWhitespace()
        }
    }

    private mutating func string() throws -> String {
        let start = self.index
        var hasEscape = false
        self.index += 1
        while let byte = self.current, byte != UInt8(ascii: "\"") {
            guard byte >= 0x20 else { throw YouTubeAskCoreError.malformedWireResponse }
            self.index += 1
            if byte == UInt8(ascii: "\\") {
                hasEscape = true
                try self.escape()
            }
        }
        try self.expect("\"")
        let raw = self.bytes[start ..< self.index]
        let decoded = hasEscape
            ? try? JSONSerialization.jsonObject(with: Data(raw), options: [.fragmentsAllowed]) as? String
            : String(bytes: raw.dropFirst().dropLast(), encoding: .utf8)
        guard let decoded else { throw YouTubeAskCoreError.malformedWireResponse }
        return decoded
    }

    private mutating func escape() throws {
        guard let byte = self.current else { throw YouTubeAskCoreError.malformedWireResponse }
        self.index += 1
        guard byte == UInt8(ascii: "u") else { return }
        guard self.index + 4 <= self.bytes.count,
              self.bytes[self.index ..< self.index + 4].allSatisfy(\.isHexDigit)
        else { throw YouTubeAskCoreError.malformedWireResponse }
        self.index += 4
    }

    private mutating func number() throws -> Double {
        let start = self.index
        if self.current == UInt8(ascii: "-") {
            self.index += 1
        }
        if self.current == UInt8(ascii: "0") {
            self.index += 1
            guard !(self.current?.isDigit ?? false) else { throw YouTubeAskCoreError.malformedWireResponse }
        } else {
            try self.digits()
        }
        if self.current == UInt8(ascii: ".") {
            self.index += 1
            try self.digits()
        }
        if self.current == UInt8(ascii: "e") || self.current == UInt8(ascii: "E") {
            self.index += 1
            if self.current == UInt8(ascii: "+") || self.current == UInt8(ascii: "-") {
                self.index += 1
            }
            try self.digits()
        }
        guard let text = String(bytes: self.bytes[start ..< self.index], encoding: .ascii), let value = Double(text) else {
            throw YouTubeAskCoreError.malformedWireResponse
        }
        return value
    }

    private mutating func digits() throws {
        guard self.current?.isDigit ?? false else { throw YouTubeAskCoreError.malformedWireResponse }
        while self.current?.isDigit ?? false {
            self.index += 1
        }
    }

    private mutating func scalar() throws -> YouTubeAskJSONValue {
        let literals: [(String, YouTubeAskJSONValue)] = [("true", .bool(true)), ("false", .bool(false)), ("null", .null)]
        for (text, value) in literals where self.bytes[self.index...].starts(with: text.utf8) {
            self.index += text.utf8.count
            return value
        }
        return try .number(self.number())
    }

    private mutating func expect(_ scalar: Unicode.Scalar) throws {
        guard self.current == UInt8(ascii: scalar) else { throw YouTubeAskCoreError.malformedWireResponse }
        self.index += 1
    }

    private mutating func skipWhitespace() {
        while self.current?.isJSONWhitespace ?? false {
            self.index += 1
        }
    }
}

extension UInt8 {
    var isDigit: Bool {
        (UInt8(ascii: "0") ... UInt8(ascii: "9")).contains(self)
    }

    var isHexDigit: Bool {
        self.isDigit || (UInt8(ascii: "a") ... UInt8(ascii: "f")).contains(self | 0x20)
    }

    var isJSONWhitespace: Bool {
        self == 0x09 || self == 0x0A || self == 0x0D || self == 0x20
    }
}
