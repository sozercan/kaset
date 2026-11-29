import Foundation

enum YouTubeSearchHistoryParser {
    private static let personalHistoryType = 35
    private static let personalHistorySubtype = 39

    static func queries(fromSuggestResponse data: Data) -> [String]? {
        guard let text = String(data: data, encoding: .utf8) else { return nil }
        var body = Substring(text.trimmingCharacters(in: .whitespacesAndNewlines))
        if body.hasSuffix(";") {
            body = body.dropLast()
        }
        let callbackCharacters = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "_.$"))
        guard let open = body.firstIndex(of: "("),
              body.last == ")",
              open > body.startIndex,
              body[..<open].unicodeScalars.allSatisfy({ callbackCharacters.contains($0) })
        else {
            return nil
        }
        let close = body.index(before: body.endIndex)

        let payload = Data(body[body.index(after: open) ..< close].utf8)
        guard let root = try? JSONSerialization.jsonObject(with: payload) as? [Any],
              root.count > 1,
              let items = root[1] as? [Any]
        else {
            return nil
        }

        var seen: Set<String> = []
        var queries: [String] = []
        for case let item as [Any] in items {
            guard let query = item.first as? String,
                  Self.isPersonalHistory(item)
            else {
                continue
            }
            let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, seen.insert(trimmed.lowercased()).inserted else { continue }
            queries.append(trimmed)
        }
        return queries
    }

    static func suggestToken(fromHTML html: String) -> String? {
        let marker = "\"PSUGGEST_TOKEN\":\""
        guard let markerRange = html.range(of: marker) else { return nil }
        let valueStart = markerRange.upperBound
        guard let valueEnd = html[valueStart...].firstIndex(of: "\"") else { return nil }
        let token = String(html[valueStart ..< valueEnd])
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        guard !token.isEmpty,
              token.count <= 256,
              token.unicodeScalars.allSatisfy({ allowed.contains($0) })
        else {
            return nil
        }
        return token
    }

    private static func isPersonalHistory(_ item: [Any]) -> Bool {
        let type = item.count > 1 ? item[1] as? Int : nil
        let subtypes = item.count > 2 ? item[2] as? [Int] ?? [] : []
        return type == Self.personalHistoryType || subtypes.contains(Self.personalHistorySubtype)
    }
}
