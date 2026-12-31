import Foundation

struct MobileProfile: Sendable {
    enum Kind: String, Sendable, CaseIterable {
        case ios = "IOS_MUSIC"
        case android = "ANDROID_MUSIC"

        var defaultVersion: String {
            self == .ios ? "9.06.4" : "5.34.51"
        }

        var headerID: String {
            self == .ios ? "26" : "21"
        }
    }

    enum Auth: Sendable, Equatable {
        case web
        case cookieOnly
        case bearer(String)
    }

    let kind: Kind
    let version: String

    init(_ kind: Kind, version: String? = nil) {
        self.kind = kind
        self.version = version ?? kind.defaultVersion
    }

    var userAgent: String {
        switch self.kind {
        case .ios: "com.google.ios.youtubemusic/\(self.version) iSL/3.4 iPhone/26.2.1 hw/iPhone18_4 (gzip)"
        case .android: "com.google.android.apps.youtube.music/\(self.version) (Linux; U; Android 13; en_US) gzip"
        }
    }

    func context(language: String) -> JSON {
        var context: [String: JSON] = [
            "clientName": .string(self.kind.rawValue), "clientVersion": .string(self.version),
            "hl": .string(language), "gl": "US", "platform": "MOBILE",
        ]
        switch self.kind {
        case .ios:
            context.merge(["osName": "iOS", "osVersion": "26.2.1", "deviceMake": "Apple", "deviceModel": "iPhone18,4"]) { $1 }
        case .android:
            context.merge(["osName": "Android", "osVersion": "13", "androidSdkVersion": 33, "clientFormFactor": "SMALL_FORM_FACTOR"]) { $1 }
        }
        return .object(context)
    }

    func apply(to headers: inout [String: String], auth: Auth, cookieHeader: String?) {
        headers["User-Agent"] = self.userAgent
        headers["X-Youtube-Client-Name"] = self.kind.headerID
        headers["X-Youtube-Client-Version"] = self.version
        switch auth {
        case .web:
            break
        case let .bearer(token):
            headers["Authorization"] = "Bearer " + token
            headers["Cookie"] = nil
        case .cookieOnly:
            headers["Cookie"] = cookieHeader
            headers["Authorization"] = nil
        }
        if headers["Cookie"] == nil {
            for field in ["X-Goog-AuthUser", "X-Goog-PageId", "X-Origin", "Origin", "Referer"] {
                headers[field] = nil
            }
        }
    }
}
