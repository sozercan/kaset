import CryptoKit
import Foundation

enum AuthCookies {
    static let primaryNames: Set = ["__Secure-3PAPISID", "SAPISID"]

    static let authNames: Set = primaryNames.union([
        "__Secure-1PAPISID", "SID", "HSID", "SSID", "APISID", "LOGIN_INFO", "SIDCC",
        "__Secure-1PSID", "__Secure-3PSID", "__Secure-1PSIDCC", "__Secure-3PSIDCC",
        "__Secure-1PSIDTS", "__Secure-3PSIDTS",
    ])

    static let loginSessionNames: Set = authNames.union([
        "LSID", "ACCOUNT_CHOOSER", "GAPS", "__Host-GAPS", "__Host-1PLSID", "__Host-3PLSID",
        "__Secure-1PLSID", "__Secure-3PLSID", "SMSV",
    ])

    static func isLoginDomain(_ domain: String) -> Bool {
        let normalized = domain.trimmingCharacters(in: .whitespaces).lowercased().drop { $0 == "." }
        return ["youtube.com", "google.com"].contains { root in
            normalized == root || normalized.hasSuffix(".\(root)")
        }
    }

    static func isLoginDomainCookie(_ cookie: HTTPCookie) -> Bool {
        self.isLoginDomain(cookie.domain)
    }

    static func isAuthCookie(_ cookie: HTTPCookie) -> Bool {
        self.authNames.contains(cookie.name) && self.isLoginDomain(cookie.domain)
    }

    static func isLoginSessionCookie(_ cookie: HTTPCookie) -> Bool {
        self.loginSessionNames.contains(cookie.name) && self.isLoginDomain(cookie.domain)
    }

    static func isExpired(_ cookie: HTTPCookie, now: Date = Date()) -> Bool {
        cookie.expiresDate.map { $0 < now } ?? false
    }

    static func cookies(_ cookies: [HTTPCookie], matching domain: String) -> [HTTPCookie] {
        let domain = domain.lowercased()
        return cookies.filter { cookie in
            let cookieDomain = cookie.domain.lowercased()
            let bareDomain = cookieDomain.hasPrefix(".") ? String(cookieDomain.dropFirst()) : cookieDomain
            return domain == bareDomain || domain.hasSuffix(".\(bareDomain)")
        }
    }

    static func sapisid(in cookies: [HTTPCookie], now: Date = Date()) -> String? {
        let youtubeCookies = self.cookies(cookies, matching: "youtube.com")
        let cookie = youtubeCookies.first { $0.name == "__Secure-3PAPISID" }
            ?? youtubeCookies.first { $0.name == "SAPISID" }
        guard let cookie, !self.isExpired(cookie, now: now) else { return nil }
        return cookie.value
    }

    static func validAuthCookies(_ cookies: [HTTPCookie]) -> [HTTPCookie] {
        let now = Date()
        return cookies.filter { self.isAuthCookie($0) && !self.isExpired($0, now: now) }
    }

    static func fingerprint(_ cookies: [HTTPCookie]) -> [String] {
        cookies.map { "\($0.domain.lowercased())|\($0.path)|\($0.name)|\($0.value)" }.sorted()
    }

    static func encodeArchive(_ cookies: [HTTPCookie]) -> Data? {
        let authCookies = self.validAuthCookies(cookies)
        guard self.sapisid(in: authCookies) != nil else { return nil }
        let entries = authCookies
            .sorted { [$0.domain.lowercased(), $0.path, $0.name].lexicographicallyPrecedes([$1.domain.lowercased(), $1.path, $1.name]) }
            .compactMap { cookie -> Data? in
                let properties = Dictionary(uniqueKeysWithValues: (cookie.properties ?? [:]).map { ($0.key.rawValue, $0.value) })
                return try? NSKeyedArchiver.archivedData(withRootObject: properties, requiringSecureCoding: false)
            }
        guard entries.count == authCookies.count else { return nil }
        let archive = NSKeyedArchiver(requiringSecureCoding: true)
        archive.encode(entries as NSArray, forKey: NSKeyedArchiveRootObjectKey)
        if let digest = Self.loginDigest(cookies) {
            archive.encode(digest as NSData, forKey: "loginDigest")
        }
        archive.finishEncoding()
        return archive.encodedData
    }

    static func matchesLiveSession(_ cookies: [HTTPCookie], archive: Data) -> Bool {
        let digest = Self.loginDigest(cookies)
        guard let digest, let decoder = try? NSKeyedUnarchiver(forReadingFrom: archive) else { return false }
        defer { decoder.finishDecoding() }
        guard decoder.containsValue(forKey: "loginDigest") else { return false }
        return decoder.decodeObject(of: NSData.self, forKey: "loginDigest") == digest as NSData
    }

    private static func loginDigest(_ cookies: [HTTPCookie]) -> Data? {
        let session = cookies.filter { Self.isLoginSessionCookie($0) && !Self.isExpired($0) }
        guard session.contains(where: { !Self.isAuthCookie($0) }) else { return nil }
        let fields = session.map { [$0.domain.lowercased(), $0.path, $0.name, $0.value] }.sorted { $0.lexicographicallyPrecedes($1) }
        guard let data = try? JSONEncoder().encode(fields) else { return nil }
        return Data(SHA256.hash(data: data))
    }

    static func decodeArchive(_ data: Data) -> [HTTPCookie] {
        let entries = (try? NSKeyedUnarchiver.unarchivedObject(ofClasses: [NSArray.self, NSData.self], from: data)) as? [Data]
        return (entries ?? []).compactMap { entry in
            let classes = [NSDictionary.self, NSString.self, NSDate.self, NSNumber.self]
            guard let dictionary = (try? NSKeyedUnarchiver.unarchivedObject(ofClasses: classes, from: entry)) as? NSDictionary else {
                return nil
            }
            var properties: [HTTPCookiePropertyKey: Any] = [:]
            for case let (key as String, value) in dictionary {
                properties[HTTPCookiePropertyKey(key)] = value
            }
            return HTTPCookie(properties: properties)
        }
    }

    static func isRestorableArchive(_ data: Data) -> Bool {
        self.sapisid(in: self.validAuthCookies(self.decodeArchive(data))) != nil
    }
}
