import Foundation

enum YouTubeSearchHistoryParser {
    static func queries(fromSuggestResponse data: Data) throws -> [String] {
        let unexpected = YTMusicError.parseError(message: "Unexpected YouTube search history response")
        guard let text = String(data: data, encoding: .utf8) else { throw unexpected }
        var body = Substring(text.trimmingCharacters(in: .whitespacesAndNewlines))
        if body.hasSuffix(";") {
            body = body.dropLast()
        }
        let callbackCharacters = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "_.$"))
        guard let open = body.firstIndex(of: "("), body.last == ")", open > body.startIndex,
              body[..<open].unicodeScalars.allSatisfy({ callbackCharacters.contains($0) }),
              let root = try? JSON(data: Data(body[body.index(after: open) ..< body.index(before: body.endIndex)].utf8)),
              case let .array(items) = root[1]
        else { throw unexpected }
        var seen = Set<String>()
        return items.compactMap { item in
            let isPersonal = item[1].int == 35 || item[2].array.contains { $0.int == 39 }
            guard isPersonal, let query = item[0].string?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !query.isEmpty, seen.insert(query.lowercased()).inserted
            else { return nil }
            return query
        }
    }

    static func suggestToken(fromHTML html: String) -> String? {
        guard let marker = html.range(of: "\"PSUGGEST_TOKEN\":\""),
              let end = html[marker.upperBound...].firstIndex(of: "\"")
        else { return nil }
        let token = String(html[marker.upperBound ..< end])
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        guard !token.isEmpty, token.count <= 256, token.unicodeScalars.allSatisfy({ allowed.contains($0) }) else { return nil }
        return token
    }
}
