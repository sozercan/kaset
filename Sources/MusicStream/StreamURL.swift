import Foundation

struct StreamURL: Sendable {
    struct Challenge: Sendable {
        let signature: String?
        let n: String?
    }

    struct Solution: Sendable {
        let signature: String?
        let n: String?
    }

    let url: URL
    private let signature: String?
    private let parameter: String
    private let n: String?

    init?(direct: String?, cipher: String?, web: Bool) {
        var raw = direct
        var signature: String?
        var parameter = "signature"
        if raw == nil, web, let cipher {
            guard let fields = URLComponents(string: "?" + cipher)?.queryItems,
                  let value = fields.first(where: { $0.name == "s" })?.value, !value.isEmpty else { return nil }
            raw = fields.first(where: { $0.name == "url" })?.value
            parameter = fields.first(where: { $0.name == "sp" })?.value ?? parameter
            guard ["sig", "signature"].contains(parameter) else { return nil }
            signature = value
        }
        guard let raw, let url = URL(string: raw), url.scheme == "https",
              url.host?.hasSuffix(".googlevideo.com") == true, url.user == nil, url.password == nil,
              url.port == nil, url.fragment == nil else { return nil }
        self.url = url
        self.signature = signature
        self.parameter = parameter
        self.n = web ? URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "n" }?.value : nil
    }

    var challenge: Challenge? {
        guard self.signature != nil || self.n != nil else { return nil }
        return Challenge(signature: self.signature, n: self.n)
    }

    func applying(_ solution: Solution) throws -> URL {
        guard var components = URLComponents(url: self.url, resolvingAgainstBaseURL: false) else { throw MusicStream.Failure.playerScript }
        var items = components.percentEncodedQueryItems ?? []
        if self.signature != nil {
            let signature = try Self.encoded(solution.signature)
            items.removeAll { $0.name == self.parameter }
            items.append(URLQueryItem(name: self.parameter, value: signature))
        }
        if let n {
            guard let value = solution.n, value != n, !value.contains("_w8_") else { throw MusicStream.Failure.playerScript }
            let encoded = try Self.encoded(value)
            items = items.map { $0.name == "n" ? URLQueryItem(name: "n", value: encoded) : $0 }
        }
        components.percentEncodedQueryItems = items
        guard let url = components.url else { throw MusicStream.Failure.playerScript }
        return url
    }

    private static func encoded(_ value: String?) throws -> String {
        guard let value, (1 ... 4096).contains(value.utf8.count),
              let encoded = value.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-._~")))
        else { throw MusicStream.Failure.playerScript }
        return encoded
    }
}
