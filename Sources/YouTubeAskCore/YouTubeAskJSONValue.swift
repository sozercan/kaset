import Foundation

package indirect enum YouTubeAskJSONValue: Equatable, Sendable {
    case object([String: YouTubeAskJSONValue])
    case array([YouTubeAskJSONValue])
    case string(String)
    case number(Double)
    case bool(Bool)
    case null

    package var object: [String: YouTubeAskJSONValue] {
        guard case let .object(value) = self else { return [:] }
        return value
    }

    package var array: [YouTubeAskJSONValue] {
        guard case let .array(value) = self else { return [] }
        return value
    }

    package var isObject: Bool {
        guard case .object = self else { return false }
        return true
    }

    package var isArray: Bool {
        guard case .array = self else { return false }
        return true
    }

    package var stringValue: String? {
        guard case let .string(value) = self else { return nil }
        return value
    }

    package subscript(key: String) -> YouTubeAskJSONValue? {
        self.object[key]
    }

    var isNonemptyString: Bool {
        !(self.stringValue ?? "").isEmpty
    }

    var commandToken: String? {
        guard let value = self.stringValue, !value.isEmpty,
              value.count <= YouTubeAskLimits.maximumCommandCharacters
        else { return nil }
        return value
    }

    func exactly(_ keys: Set<String>) -> YouTubeAskJSONValue? {
        self.isObject && Set(self.object.keys) == keys ? self : nil
    }
}
