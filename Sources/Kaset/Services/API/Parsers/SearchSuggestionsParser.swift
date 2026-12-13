import Foundation

enum SearchSuggestionsParser {
    static func parse(_ json: JSON) -> [SearchSuggestion] {
        var seen = Set<String>()
        return json["contents"].array
            .flatMap { $0["searchSuggestionsSectionRenderer", "contents"].array }
            .compactMap { item in
                let renderer = item["searchSuggestionRenderer"].exists ? item["searchSuggestionRenderer"] : item["historySuggestionRenderer"]
                let runs = renderer["suggestion", "runs"].array.compactMap { $0["text"].string }.joined()
                return runs.isEmpty ? nil : SearchSuggestion(query: runs)
            }
            .filter { seen.insert($0.query).inserted }
    }
}
