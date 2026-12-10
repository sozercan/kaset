import Foundation

enum WireAudit {
    private typealias Frames = (chunks: [JSON], note: String?)

    static let frameLimit = 256
    static let frameBytes = 4 * 1_048_576
    private static let limitNote = "frame exceeds 4 MiB audit limit"
    private static let mediaTypes: Set = [
        "application/ecmascript", "application/javascript", "application/json", "application/octet-stream",
        "application/problem+json", "application/xhtml+xml", "text/ecmascript", "text/html", "text/javascript", "text/plain",
    ]

    static func summary(_ response: WireResponse) -> String {
        var lines = [
            "Wire response audit", "  HTTP status: \(response.status)",
            "  Content type: " + (response.mediaType.map { Self.mediaTypes.contains($0) ? $0 : "other" } ?? "unknown"),
            "  Byte count: \(response.data.count)",
        ]
        guard response.data.count <= InnerTube.responseLimit else {
            return (lines + ["  Classification: response exceeds 32 MiB audit limit", "  Response bytes: not parsed or displayed"])
                .joined(separator: "\n")
        }
        let (classification, chunks) = Self.decode(response.data)
        lines += ["  Classification: " + classification, "  JSON chunk count: \(chunks.count)"]
        guard !chunks.isEmpty else {
            return (lines + ["  Top-level keys: unavailable", "  Response bytes: not displayed"]).joined(separator: "\n")
        }
        lines += Self.topLevelKeys(chunks) + Self.renderers(chunks)
        let root: JSON = chunks.count == 1 && chunks[0].kind == "object" ? chunks[0] : ["wireChunks": .array(chunks)]
        let report = AskResponseAudit(root)
        lines += report.hasEvidence ? [report.rendered] : []
        return lines.joined(separator: "\n")
    }

    static func stripXSSI(_ data: Data) -> (bytes: [UInt8], hadXSSI: Bool) {
        var bytes = ArraySlice(data).dropFirst(data.starts(with: [0xEF, 0xBB, 0xBF]) ? 3 : 0).drop(while: Self.isSpace)
        let prefix = [")]}'", "for(;;);", "while(1);"].map { Array($0.utf8) }.first { bytes.starts(with: $0) }
        guard let prefix else { return (Array(Self.trim(bytes)), false) }
        bytes = bytes.dropFirst(prefix.count)
        bytes = bytes.dropFirst(bytes.first == UInt8(ascii: ",") ? 1 : 0)
        return (Array(Self.trim(bytes)), true)
    }

    private static func decode(_ data: Data) -> (String, [JSON]) {
        let (bytes, hadXSSI) = Self.stripXSSI(data)
        let prefix = hadXSSI ? "XSSI-prefixed " : ""
        guard !bytes.isEmpty else { return (prefix + "empty response", []) }
        if let json = Self.parse(bytes[...]) {
            guard case let .array(array) = json else { return (prefix + "JSON " + (json.kind == "object" ? "object" : "scalar"), [json]) }
            let suffix = array.count > Self.frameLimit ? " (truncated to \(Self.frameLimit) frames)" : ""
            return (prefix + "JSON array" + suffix, Array(array.prefix(Self.frameLimit)))
        }
        for (name, parser) in [("length-prefixed JSON stream", Self.lengthPrefixed), ("newline-delimited JSON stream", Self.newlineDelimited)] {
            if let frames = parser(bytes) {
                return (prefix + name + (frames.note.map { " (\($0))" } ?? ""), frames.chunks)
            }
        }
        let text = String(data: Data(bytes), encoding: .utf8) != nil && !bytes.contains(0)
            && bytes.count { $0 < 32 && !Self.isSpace($0) } * 10 <= bytes.count
        return (prefix + (text ? "opaque text response" : "opaque/binary response"), [])
    }

    private static func lengthPrefixed(_ bytes: [UInt8]) -> Frames? {
        var rest = bytes[...]
        var chunks: [JSON] = []
        while true {
            rest = rest.drop(while: Self.isSpace)
            guard !rest.isEmpty else { break }
            guard chunks.count < Self.frameLimit else { return (chunks, "truncated at \(Self.frameLimit) frames") }
            guard let end = rest.firstIndex(where: { $0 == 10 || $0 == 13 }) else { return nil }
            let digits = Self.trim(rest[..<end])
            guard !digits.isEmpty, digits.allSatisfy({ (48 ... 57).contains($0) }) else { return nil }
            let length = Int(String(decoding: digits, as: UTF8.self)) ?? Int.max
            guard length > 0 else { return nil }
            guard length <= Self.frameBytes else { return (chunks, Self.limitNote) }
            rest = rest[end...]
            rest = rest.dropFirst(rest.starts(with: [13, 10]) ? 2 : 1)
            guard length <= rest.count, let chunk = Self.parse(rest.prefix(length)) else { return nil }
            chunks.append(chunk)
            rest = rest.dropFirst(length)
        }
        return chunks.isEmpty ? nil : (chunks, nil)
    }

    private static func newlineDelimited(_ bytes: [UInt8]) -> Frames? {
        var chunks: [JSON] = []
        for line in bytes.split(separator: 10).map(Self.trim) where !line.isEmpty {
            guard chunks.count < Self.frameLimit else { return (chunks, "truncated at \(Self.frameLimit) frames") }
            guard line.count <= Self.frameBytes else { return (chunks, Self.limitNote) }
            guard !line.allSatisfy({ (48 ... 57).contains($0) }), let chunk = Self.parse(line[...]) else { return nil }
            chunks.append(chunk)
        }
        return chunks.count >= 2 ? (chunks, nil) : nil
    }

    private static func topLevelKeys(_ chunks: [JSON]) -> [String] {
        var truncated = chunks.contains { $0.array.count > 2048 }
        let objects = chunks.flatMap { $0.kind == "array" ? Array($0.array.prefix(2048)) : [$0] }.map(\.object).filter { !$0.isEmpty }
        var keys = Set<String>()
        for object in objects {
            truncated = truncated || object.count > 128
            keys.formUnion(object.keys.sorted().prefix(128).map { AskResponseAudit.safeKey($0) ?? "<redacted-key>" })
        }
        let sorted = keys.sorted()
        let more = sorted.count > 30 ? " (+\(sorted.count - 30) more)" : ""
        let line = sorted.isEmpty ? "  Top-level keys: none (array or scalar root)"
            : "  Top-level keys (\(sorted.count)): \(sorted.prefix(30).joined(separator: ", "))\(more)"
        return [line] + (truncated ? ["  Top-level key collection truncated"] : [])
    }

    private static func renderers(_ chunks: [JSON]) -> [String] {
        var counts: [String: Int] = [:]
        var visited = 0
        var truncated = false
        func walk(_ value: JSON, depth: Int) {
            guard depth <= 80, visited < 100_000 else {
                truncated = true
                return
            }
            visited += 1
            let children = value.children
            truncated = truncated || children.count > 2048
            for (key, nested) in children.prefix(2048) {
                if let key, key.hasSuffix("Renderer") || key.hasSuffix("ViewModel") {
                    counts[AskResponseAudit.safeKey(key) ?? "<redacted-renderer-key>", default: 0] += 1
                }
                walk(nested, depth: depth + 1)
            }
        }
        chunks.forEach { walk($0, depth: 0) }
        let limitLine = truncated ? ["traversal bounded after \(visited) nodes"] : []
        guard !counts.isEmpty else {
            return ["  Renderer/view-model keys: none detected"] + (truncated ? ["  Renderer traversal truncated after \(visited) nodes"] : [])
        }
        let sorted = Section.byCount(counts)
        let more = sorted.count > 20 ? ["+\(sorted.count - 20) more type(s)"] : []
        return ["  Renderer/view-model keys:"] + (sorted.prefix(20).map { "\($0.key): \($0.value)" } + more + limitLine).map { "    - " + $0 }
    }

    static func parse(_ bytes: ArraySlice<UInt8>) -> JSON? {
        try? JSON(data: Data(bytes))
    }

    static func trim(_ bytes: ArraySlice<UInt8>) -> ArraySlice<UInt8> {
        bytes.drop(while: self.isSpace).reversed().drop(while: self.isSpace).reversed()[...]
    }

    static func isSpace(_ byte: UInt8) -> Bool {
        byte == 9 || byte == 10 || byte == 13 || byte == 32
    }
}
