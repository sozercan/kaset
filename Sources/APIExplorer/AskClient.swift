import Foundation
import YouTubeAskCore

enum AskExchangeError: Error {
    case tooLarge
    case configuration
    case network(any Error)
    case http(WireResponse)
    case undecodable(WireResponse)
    case signedOut(WireResponse, YouTubeAskWireEnvelope)

    var response: WireResponse? {
        switch self {
        case let .http(response), let .undecodable(response), let .signedOut(response, _): response
        case .tooLarge, .configuration, .network: nil
        }
    }
}

struct AskRuntime: Sendable {
    let key: String
    let clientVersion: String
    let visitorData: String

    static func load(_ credentials: Credentials) async throws -> AskRuntime {
        let page = try await InnerTube.webConfiguration(.youtube, cookies: credentials.cookies, timeout: 10)
        guard (200 ... 399).contains(page.status), let html = page.html,
              let key = InnerTube.configValue("INNERTUBE_API_KEY", in: html), let version = InnerTube.clientVersion(in: html),
              let visitor = InnerTube.configValue("VISITOR_DATA", in: html), !key.isEmpty, !version.isEmpty, !visitor.isEmpty
        else { throw AskExchangeError.configuration }
        return AskRuntime(key: key, clientVersion: version, visitorData: visitor)
    }
}

struct AskClient: Sendable {
    let profile: YouTubeAskRequestProfile
    let runtime: AskRuntime?
    let credentials: Credentials

    var name: String {
        switch self.profile {
        case .fixedProduction: "fixed-production-single-proof"
        case .fixedProductionWithAllSIDProofs: "fixed-production-all-proofs"
        default: "runtime-web-all-proofs"
        }
    }

    func post(_ endpoint: String, _ body: Data) async throws -> WireResponse {
        let visitor = self.profile.usesVisitorData ? self.runtime?.visitorData : nil
        let key = self.profile.includesRuntimeAPIParameter ? self.runtime?.key : nil
        guard case var .object(object) = try JSON(data: body), let cookie = self.credentials.cookieHeader,
              let authorization = self.credentials.authorization(allProofs: self.profile.usesAllSIDProofs),
              !self.profile.usesVisitorData || visitor != nil, !self.profile.includesRuntimeAPIParameter || key != nil
        else { throw AskExchangeError.configuration }
        var client: [String: JSON] = [
            "clientName": "WEB", "clientVersion": .string(self.profile.clientVersion), "hl": "en", "gl": "US",
            "browserName": "Safari", "browserVersion": "17.0", "osName": "Macintosh", "osVersion": "10_15_7", "platform": "DESKTOP",
            "userAgent": .string(HTTP.userAgent), "utcOffsetMinutes": .number(Double(TimeZone.current.secondsFromGMT() / 60)),
        ]
        client["visitorData"] = visitor.map(JSON.string)
        object["context"] = ["client": .object(client), "user": ["lockedSafetyMode": false]]
        let origin = Target.youtube.origin
        var headers = [
            "Content-Type": "application/json", "User-Agent": HTTP.userAgent, "Origin": origin, "Referer": origin,
            "X-Origin": origin, "X-Goog-AuthUser": "0", "Cookie": cookie, "Authorization": authorization,
        ]
        headers["X-Goog-Visitor-Id"] = visitor
        return try await InnerTube.post(InnerTube.url(.youtube, endpoint, key: key), headers: headers, body: JSON.object(object).data())
    }

    func exchange(_ endpoint: String, _ body: Data) async throws(AskExchangeError) -> (WireResponse, YouTubeAskWireEnvelope) {
        try await Ask.exchange { try await self.post(endpoint, body) }
    }
}

enum Ask {
    private static let summaryLabels: Set = [
        "summary", "video summary", "summary of this video", "summarize", "summarise", "summarize video", "summarise video",
        "summarize this video", "summarise this video", "summarize the video", "summarise the video", "summarize key points",
        "summarise key points", "summarize the key points", "summarise the key points", "give me a summary",
        "give me a summary of this video", "provide a summary",
    ]

    static func isVideoID(_ value: String) -> Bool {
        let allowed = CharacterSet(charactersIn: "-_abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")
        return (6 ... 20).contains(value.count) && value.unicodeScalars.allSatisfy(allowed.contains)
    }

    static func isSummaryLabel(_ label: String) -> Bool {
        let folded = label.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current).lowercased()
        let normalized = folded.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return Self.summaryLabels.contains(normalized.trimmingCharacters(in: CharacterSet(charactersIn: " .!?…")))
    }

    static func sanitized(_ value: String, limit: Int = 16000) -> String {
        let bidi: Set<UInt32> = [0x061C, 0x200E, 0x200F, 0x202A, 0x202B, 0x202C, 0x202D, 0x202E, 0x2066, 0x2067, 0x2068, 0x2069]
        let kept = value.unicodeScalars.filter { scalar in
            !bidi.contains(scalar.value) && (!CharacterSet.controlCharacters.contains(scalar) || scalar == "\n" || scalar == "\t")
        }
        let replacements = [
            ("\\u001B\\[[0-?]*[ -/]*[@-~]", ""), ("(?i)https?://[^\\s)>]+", "<link omitted>"),
            ("(?<![A-Za-z0-9])[A-Za-z0-9_-]{48,}(?![A-Za-z0-9])", "<opaque text omitted>"),
        ]
        let result = replacements.reduce(String(String.UnicodeScalarView(kept))) { text, rule in
            guard let expression = try? NSRegularExpression(pattern: rule.0) else { return text }
            return expression.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: rule.1)
        }.trimmingCharacters(in: .whitespacesAndNewlines)
        return result.count > limit ? String(result.prefix(limit)) + "\n[…output truncated…]" : result
    }

    static func message(_ message: YouTubeAskParsedMessage) -> String {
        self.sanitized(message.text) + (message.wasTruncated ? "\n[…answer truncated by safety limit…]" : "")
    }

    static func session(_ envelope: YouTubeAskWireEnvelope) -> Session {
        var visited = 0
        var states = Set<Bool>()
        var truncated = false
        func walk(_ value: YouTubeAskJSONValue, depth: Int) {
            guard depth <= 40, visited < 50000 else {
                truncated = true
                return
            }
            visited += 1
            switch value {
            case let .object(object):
                if case let .bool(state)? = object["responseContext"]?.objectValue?["mainAppWebResponseContext"]?.objectValue?["loggedOut"] {
                    states.insert(state)
                }
                object.values.forEach { walk($0, depth: depth + 1) }
            case let .array(array):
                array.forEach { walk($0, depth: depth + 1) }
            default:
                break
            }
        }
        envelope.roots.forEach { walk($0, depth: 0) }
        return Session(loggedOut: truncated ? states.filter(\.self) : states)
    }

    static func wireFormat(_ envelope: YouTubeAskWireEnvelope) -> String {
        let format = switch envelope.format {
        case .jsonObject: "json-object"
        case .jsonArray: "json-array"
        case .newlineDelimitedJSON: "newline-delimited-json"
        case .lengthPrefixedJSON: "length-prefixed-json"
        }
        return (envelope.hadXSSIPrefix ? "xssi-" : "") + format
    }

    static func exchange(_ send: () async throws -> WireResponse) async throws(AskExchangeError) -> (WireResponse, YouTubeAskWireEnvelope) {
        let response: WireResponse
        do {
            response = try await send()
        } catch let error as AskExchangeError {
            throw error
        } catch is ResponseSizeLimitError {
            throw .tooLarge
        } catch {
            throw .network(error)
        }
        guard response.succeeded else { throw .http(response) }
        guard let envelope = try? YouTubeAskWireDecoder.decode(response.data) else { throw .undecodable(response) }
        guard Self.session(envelope) == .signedIn else { throw .signedOut(response, envelope) }
        return (response, envelope)
    }
}
