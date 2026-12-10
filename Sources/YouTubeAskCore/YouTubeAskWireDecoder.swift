import Foundation

package struct YouTubeAskWireEnvelope: Sendable {
    package enum Format: Equatable, Sendable {
        case jsonObject
        case jsonArray
        case newlineDelimitedJSON
        case lengthPrefixedJSON
    }

    package let format: Format
    package let hadXSSIPrefix: Bool
    package let roots: [YouTubeAskJSONValue]
}

package enum YouTubeAskWireDecoder {
    private static let xssiPrefixes = [")]}'", "for(;;);", "while(1);"].map { Array($0.utf8) }

    package static func decode(_ data: Data) throws -> YouTubeAskWireEnvelope {
        guard data.count <= YouTubeAskLimits.maximumResponseBytes else { throw YouTubeAskCoreError.responseTooLarge }
        var bytes = ArraySlice(data)
        if bytes.starts(with: [0xEF, 0xBB, 0xBF]) {
            bytes = bytes.dropFirst(3)
        }
        bytes = bytes.drop(while: \.isJSONWhitespace)
        let prefix = Self.xssiPrefixes.first { bytes.starts(with: $0) }
        if let prefix {
            bytes = bytes.dropFirst(prefix.count)
            if bytes.first == UInt8(ascii: ",") {
                bytes = bytes.dropFirst()
            }
            bytes = bytes.drop(while: \.isJSONWhitespace)
        }
        let (format, roots) = try Self.frames(Array(bytes))
        return YouTubeAskWireEnvelope(format: format, hadXSSIPrefix: prefix != nil, roots: roots)
    }

    private static func frames(_ bytes: [UInt8]) throws -> (YouTubeAskWireEnvelope.Format, [YouTubeAskJSONValue]) {
        let plain = Self.trimmed(bytes[...])
        guard !plain.isEmpty else { throw YouTubeAskCoreError.emptyResponse }
        var budget = YouTubeAskJSONReader.Budget()
        let lengthPrefixed = try Self.lengthPrefixed(bytes, budget: &budget)
        if !lengthPrefixed.isEmpty {
            return (.lengthPrefixedJSON, lengthPrefixed)
        }
        if plain.count <= YouTubeAskLimits.maximumFrameBytes, let root = try Self.frame(plain, budget: &budget) {
            return (root.isArray ? .jsonArray : .jsonObject, [root])
        }
        let newlineDelimited = try Self.newlineDelimited(bytes, budget: &budget)
        if !newlineDelimited.isEmpty {
            return (.newlineDelimitedJSON, newlineDelimited)
        }
        throw plain.count > YouTubeAskLimits.maximumFrameBytes
            ? YouTubeAskCoreError.frameTooLarge
            : YouTubeAskCoreError.malformedWireResponse
    }

    private static func frame(
        _ bytes: ArraySlice<UInt8>,
        budget: inout YouTubeAskJSONReader.Budget
    ) throws -> YouTubeAskJSONValue? {
        var trial = budget
        let root: YouTubeAskJSONValue
        do {
            root = try YouTubeAskJSONReader.read(Array(bytes), budget: &trial)
        } catch YouTubeAskCoreError.malformedWireResponse {
            return nil
        }
        guard root.isObject || root.isArray else { throw YouTubeAskCoreError.unsupportedJSONRoot }
        budget = trial
        return root
    }

    private static func requiredFrame(
        _ bytes: ArraySlice<UInt8>,
        count: Int,
        budget: inout YouTubeAskJSONReader.Budget
    ) throws -> YouTubeAskJSONValue {
        guard count < YouTubeAskLimits.maximumFrames else { throw YouTubeAskCoreError.tooManyFrames }
        guard bytes.count <= YouTubeAskLimits.maximumFrameBytes else { throw YouTubeAskCoreError.frameTooLarge }
        guard let root = try frame(bytes, budget: &budget) else { throw YouTubeAskCoreError.malformedWireResponse }
        return root
    }

    private static func lengthPrefixed(
        _ bytes: [UInt8],
        budget: inout YouTubeAskJSONReader.Budget
    ) throws -> [YouTubeAskJSONValue] {
        var rest = bytes[...]
        var roots: [YouTubeAskJSONValue] = []
        while true {
            rest = rest.drop(while: \.isJSONWhitespace)
            guard let first = rest.first else { return roots }
            guard first.isDigit, let lineEnd = rest.firstIndex(where: { $0 == 0x0A || $0 == 0x0D }) else {
                if roots.isEmpty {
                    return []
                }
                throw YouTubeAskCoreError.malformedWireResponse
            }
            let length = try Self.frameLength(Self.trimmed(rest[..<lineEnd]))
            rest = rest[lineEnd...]
            rest = rest.starts(with: [0x0D, 0x0A]) ? rest.dropFirst(2) : rest.dropFirst()
            guard length <= rest.count else { throw YouTubeAskCoreError.malformedWireResponse }
            try roots.append(Self.requiredFrame(rest.prefix(length), count: roots.count, budget: &budget))
            rest = rest.dropFirst(length)
        }
    }

    private static func frameLength(_ digits: ArraySlice<UInt8>) throws -> Int {
        guard !digits.isEmpty, digits.allSatisfy(\.isDigit) else { throw YouTubeAskCoreError.malformedWireResponse }
        var length = 0
        for byte in digits {
            let digit = Int(byte - UInt8(ascii: "0"))
            guard length <= (YouTubeAskLimits.maximumFrameBytes - digit) / 10 else {
                throw YouTubeAskCoreError.frameTooLarge
            }
            length = length * 10 + digit
        }
        guard length > 0 else { throw YouTubeAskCoreError.malformedWireResponse }
        return length
    }

    private static func newlineDelimited(
        _ bytes: [UInt8],
        budget: inout YouTubeAskJSONReader.Budget
    ) throws -> [YouTubeAskJSONValue] {
        guard bytes.contains(0x0A) else { return [] }
        var roots: [YouTubeAskJSONValue] = []
        for line in bytes.split(separator: 0x0A, omittingEmptySubsequences: false) {
            guard line.count <= YouTubeAskLimits.maximumFrameBytes else { throw YouTubeAskCoreError.frameTooLarge }
            let trimmedLine = Self.trimmed(line)
            guard !trimmedLine.isEmpty else { continue }
            try roots.append(Self.requiredFrame(trimmedLine, count: roots.count, budget: &budget))
        }
        return roots
    }

    private static func trimmed(_ bytes: ArraySlice<UInt8>) -> ArraySlice<UInt8> {
        let start = bytes.drop(while: \.isJSONWhitespace)
        guard let last = start.lastIndex(where: { !$0.isJSONWhitespace }) else { return [] }
        return start[...last]
    }
}
