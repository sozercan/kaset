import Foundation

enum YouTubeAskOpaqueTextFilter {
    private static let tokenScalars = CharacterSet(charactersIn: "-.=_")
        .union(CharacterSet(charactersIn: "0" ... "9"))
        .union(CharacterSet(charactersIn: "A" ... "Z"))
        .union(CharacterSet(charactersIn: "a" ... "z"))
    private static let hexScalars = CharacterSet(charactersIn: "0123456789abcdefABCDEF")

    static func redacting(_ value: String) -> String {
        var result = ""
        var token = String.UnicodeScalarView()
        for scalar in value.unicodeScalars {
            if Self.tokenScalars.contains(scalar) {
                token.append(scalar)
                continue
            }
            result += Self.redacted(String(token))
            token.removeAll(keepingCapacity: true)
            result.unicodeScalars.append(scalar)
        }
        return result + Self.redacted(String(token))
    }

    private static func redacted(_ token: String) -> String {
        self.isLikelyOpaque(token) ? "[opaque omitted]" : token
    }

    private static func isLikelyOpaque(_ value: String) -> Bool {
        let parts = value.split(separator: "-", omittingEmptySubsequences: false)
        if parts.map(\.count) == [8, 4, 4, 4, 12], parts.joined().unicodeScalars.allSatisfy(Self.hexScalars.contains) {
            return true
        }
        let scalars = value.unicodeScalars.filter { $0 != "=" }
        guard scalars.count >= 48 else { return false }
        let frequencies = Dictionary(scalars.map { ($0, 1) }, uniquingKeysWith: +)
        let maximumFrequency = frequencies.values.max() ?? scalars.count
        if scalars.allSatisfy(Self.hexScalars.contains), frequencies.count >= 8 {
            return true
        }
        let categories: [CharacterSet] = [.lowercaseLetters, .uppercaseLetters, .decimalDigits, Self.tokenScalars]
        let categoryCount = Set(scalars.map { scalar in categories.firstIndex { $0.contains(scalar) } }).count
        if frequencies.count >= 12, categoryCount >= 2, maximumFrequency * 4 <= scalars.count {
            return true
        }
        return scalars.count >= 64 && frequencies.count >= 16 && maximumFrequency * 5 <= scalars.count
    }
}
