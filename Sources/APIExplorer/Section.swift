import Foundation

struct Section: Sendable {
    let title: String
    let lines: @Sendable (JSON) -> [String]

    func render(_ json: JSON) -> String {
        let lines = self.lines(json)
        return lines.isEmpty ? "" : "\n\(self.title):\n" + lines.joined(separator: "\n") + "\n"
    }

    static func tally(_ keys: some Sequence<String>) -> [String: Int] {
        Dictionary(keys.map { ($0, 1) }, uniquingKeysWith: +)
    }

    static func byCount(_ counts: [String: Int]) -> [(key: String, value: Int)] {
        counts.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
    }

    static func counts(_ counts: [String: Int]) -> String {
        counts.isEmpty ? "none" : self.byCount(counts).map { "\($0.key)=\($0.value)" }.joined(separator: ", ")
    }

    static func scalar(_ json: JSON) -> String {
        switch json {
        case let .string(string): string
        case let .number(number): Int(exactly: number).map(String.init) ?? String(number)
        case let .bool(bool): String(bool)
        default: json.kind
        }
    }
}

func terminalSafe(_ value: String) -> String {
    value.unicodeScalars.map { scalar in
        CharacterSet.controlCharacters.contains(scalar) ? String(format: "\\u{%04X}", scalar.value) : String(scalar)
    }.joined()
}

enum Session: Equatable {
    case guest
    case signedIn
    case unknown

    init(loggedOut states: Set<Bool>) {
        self = states.contains(true) ? .guest : (states.contains(false) ? .signedIn : .unknown)
    }
}
