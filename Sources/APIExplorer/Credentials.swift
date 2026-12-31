import CommonCrypto
import Foundation

struct Credentials: Sendable {
    let cookies: [HTTPCookie]
    let target: Target

    static func load(_ target: Target, from file: URL? = Self.backupFile()) -> Credentials? {
        guard let file else { return nil }
        guard let data = try? Data(contentsOf: file) else {
            print("⚠️ Cookie file exists but failed to read: \(file.path)")
            return nil
        }
        guard let archive = try? NSKeyedUnarchiver.unarchivedObject(ofClasses: [NSArray.self, NSData.self], from: data) as? [Data] else {
            print("⚠️ Cookie file exists but failed to unarchive. File may be corrupted or use a different format.")
            print("   Path: \(file.path)\n   Size: \(data.count) bytes")
            return nil
        }
        let classes = [NSDictionary.self, NSString.self, NSDate.self, NSNumber.self]
        let cookies = archive.compactMap { entry -> HTTPCookie? in
            guard let properties = try? NSKeyedUnarchiver.unarchivedObject(ofClasses: classes, from: entry) as? NSDictionary else {
                return nil
            }
            var converted: [HTTPCookiePropertyKey: Any] = [:]
            for (key, value) in properties {
                if let key = key as? String {
                    converted[HTTPCookiePropertyKey(key)] = value
                }
            }
            return HTTPCookie(properties: converted)
        }
        return cookies.isEmpty ? nil : Credentials(cookies: cookies, target: target)
    }

    static func backupFile(
        appSupport: URL? = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> URL? {
        guard let appSupport else { return nil }
        let exists = { (url: URL) in FileManager.default.fileExists(atPath: url.path) }
        for bundleID in ["com.sertacozercan.Kaset.debug", "com.sertacozercan.Kaset"] {
            let file = homeDirectory.appendingPathComponent(
                "Library/Containers/\(bundleID)/Data/Library/Application Support/Kaset/cookies.dat"
            )
            if exists(file) {
                return file
            }
            if exists(file.deletingLastPathComponent()) {
                return nil
            }
        }
        let legacy = appSupport.appendingPathComponent("Kaset/cookies.dat")
        return exists(legacy) ? legacy : nil
    }

    static func matching(_ cookies: [HTTPCookie], host: String) -> [HTTPCookie] {
        let host = host.lowercased()
        return cookies.filter { cookie in
            let domain = cookie.domain.lowercased()
            let bare = domain.hasPrefix(".") ? String(domain.dropFirst()) : domain
            return !bare.isEmpty && (host == bare || host.hasSuffix("." + bare))
        }
    }

    var matching: [HTTPCookie] {
        Self.matching(self.cookies, host: self.target.host)
    }

    var cookieHeader: String? {
        let matching = self.matching
        return matching.isEmpty ? nil : HTTPCookie.requestHeaderFields(with: matching)["Cookie"]
    }

    var isUsable: Bool {
        self.value("SAPISID", "__Secure-3PAPISID") != nil && self.cookieHeader != nil
    }

    func value(_ names: String...) -> String? {
        let matching = self.matching
        return names.lazy.compactMap { name in matching.first { $0.name == name }?.value }.first
    }

    func authorization(allProofs: Bool) -> String? {
        let timestamp = Int(Date().timeIntervalSince1970)
        var proofs = [("SAPISIDHASH", self.value("SAPISID", "__Secure-3PAPISID"))]
        proofs += allProofs ? [("SAPISID1PHASH", self.value("__Secure-1PAPISID")), ("SAPISID3PHASH", self.value("__Secure-3PAPISID"))] : []
        let values = proofs.compactMap { scheme, sid in
            sid.map { "\(scheme) \(timestamp)_\(Self.sha1("\(timestamp) \($0) \(self.target.origin)"))" }
        }
        return values.isEmpty ? nil : values.joined(separator: " ")
    }

    private static func sha1(_ input: String) -> String {
        let data = Data(input.utf8)
        var hash = [UInt8](repeating: 0, count: Int(CC_SHA1_DIGEST_LENGTH))
        data.withUnsafeBytes { _ = CC_SHA1($0.baseAddress, CC_LONG($0.count), &hash) }
        return hash.map { String(format: "%02x", $0) }.joined()
    }
}
