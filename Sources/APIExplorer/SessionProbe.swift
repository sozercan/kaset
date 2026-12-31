import Foundation

enum SessionIdentity: Equatable {
    case primary
    case requestedBrand
    case otherBrand(length: Int)
    case absent
    case malformed

    init(dataSyncID: String?, expectedBrand: String?) {
        guard let dataSyncID, !dataSyncID.isEmpty else {
            self = .absent
            return
        }
        let parts = dataSyncID.components(separatedBy: "||")
        if parts.count != 2 || parts[0].isEmpty {
            self = .malformed
        } else if parts[1].isEmpty {
            self = .primary
        } else {
            self = parts[0] == expectedBrand ? .requestedBrand : .otherBrand(length: parts[0].count)
        }
    }

    func verdict(compact: Bool) -> [String] {
        let stage2 = "INFORMATIVE, not disqualifying — URLSession can't run the JS the switch may rely on; Stage 2 decides."
        let detailed = "This is INFORMATIVE, not disqualifying — Stage 2 (live WebView) is authoritative."
        let history = "(History WRITE still requires the live WebView's videostats pings"
        switch (self, compact) {
        case (.absent, true): return ["DATASYNC_ID: (absent) — interstitial/challenge page. INCONCLUSIVE; Stage 2 (live WebView) is authoritative."]
        case (.absent, false):
            return ["DATASYNC_ID: (absent) — likely a consent/login interstitial, not a watch/home page.",
                    "→ INCONCLUSIVE. The live WebView (Stage 2) is the authority; URLSession can hit challenge pages a browser would not."]
        case (.malformed, true): return ["DATASYNC_ID: (malformed) — unexpected format. INCONCLUSIVE; Stage 2 (live WebView) is authoritative."]
        case (.malformed, false):
            return ["DATASYNC_ID: (malformed) — missing expected two-half format.", "→ INCONCLUSIVE. The live WebView (Stage 2) is the authority."]
        case (.requestedBrand, true): return ["DATASYNC_ID identity == requested brand pageId → ✅ FLIPPED at the cookie level.", "   \(history) — Stage 2.)"]
        case (.requestedBrand, false):
            return ["DATASYNC_ID identity: requested brand", "→ ✅ FLIPPED to brand: the signin navigation re-points session identity at the cookie level.",
                    "   \(history) — verify in Stage 2.)"]
        case (.primary, true): return ["DATASYNC_ID identity: primary → ❌ not flipped.", "   " + stage2]
        case (.primary, false):
            return ["DATASYNC_ID identity: primary",
                    "→ ❌ NOT flipped (still primary). Either URLSession hit an interstitial, or the switch needs the JS/browser context.", "   " + detailed]
        case let (.otherBrand(length), true): return ["DATASYNC_ID identity: other brand (<\(length) chars>) → ❌ not flipped to requested brand.", "   " + stage2]
        case let (.otherBrand(length), false):
            return ["DATASYNC_ID identity: other brand (<\(length) chars>)",
                    "→ ❌ NOT flipped to requested brand (resolved to a different delegated brand session).", "   " + detailed]
        }
    }
}

enum SessionProbe {
    static func isPageURL(_ url: URL) -> Bool {
        url.scheme?.lowercased() == "https" && ["music.youtube.com", "www.youtube.com"].contains(url.host?.lowercased() ?? "")
    }

    static func ytcfg(_ page: String?, settings: Settings) async {
        guard let url = URL(string: page ?? settings.target.origin + "/") else { return print("❌ Invalid URL: [redacted]") }
        guard Self.isPageURL(url) else { return print("❌ ytcfg probe URL must be an HTTPS YouTube page (music.youtube.com or www.youtube.com).") }
        print("🔬 ytcfg identity probe\n=======================\n\nGET \(Self.redacted(url))")
        settings.brand.map { print("(comparing the page identity with brand \($0); the page request itself uses the cookie session)") }
        print("")
        let cookies = settings.credentials?.cookies ?? []
        if cookies.isEmpty {
            print("⚠️  No app cookies found — probing as a signed-out session.\n")
        }
        do {
            let response = try await HTTP.get(url, cookies: cookies, redirects: .follow)
            guard let html = response.html else { return print("❌ HTTP \(response.status) — could not decode page body") }
            print("✅ HTTP \(response.status), \(response.data.count) bytes\n")
            let values = ["DATASYNC_ID", "DELEGATED_SESSION_ID"].map { InnerTube.configValue($0, in: html) }
            let index = InnerTube.configValue("SESSION_INDEX", in: html) ?? InnerTube.configValue("SESSION_INDEX", in: html, pattern: "(-?[0-9]+)")
            let loggedIn = InnerTube.configValue("LOGGED_IN", in: html, pattern: "(true|false)")
            print("DATASYNC_ID:           \(Self.shape(values[0]))")
            print("  → session identity: " + Self.identity(values[0], brand: settings.brand))
            print("DELEGATED_SESSION_ID:  \(Self.shape(values[1]))\nSESSION_INDEX:         \(index ?? "(absent)")")
            print("LOGGED_IN:             \(loggedIn ?? "(absent)")")
            let missing = zip(["DATASYNC_ID", "DELEGATED_SESSION_ID", "SESSION_INDEX"], values + [index]).filter { settings.verbose && $0.1 == nil }
            missing.forEach { print("  (note: \($0.0) not found in page ytcfg)") }
        } catch {
            print("❌ Error: \(error.localizedDescription)")
        }
    }

    private static func identity(_ dataSyncID: String?, brand: String?) -> String {
        switch SessionIdentity(dataSyncID: dataSyncID, expectedBrand: brand) {
        case .requestedBrand: "✅ requested brand"
        case .primary: "primary"
        case let .otherBrand(length): brand == nil ? "brand (<\(length) chars>)" : "❌ different brand (<\(length) chars>)"
        case .absent: "unknown (DATASYNC_ID absent)"
        case .malformed: "unknown (DATASYNC_ID malformed)"
        }
    }

    static func shape(_ value: String?) -> String {
        guard let value, !value.isEmpty else { return "(absent/empty)" }
        guard let pipe = value.range(of: "||") else { return "<\(value.count) chars>" }
        let describe = { (part: Substring) in part.isEmpty ? "(empty)" : "<\(part.count) chars>" }
        return describe(value[..<pipe.lowerBound]) + "||" + describe(value[pipe.upperBound...])
    }

    private static func redacted(_ url: URL) -> String {
        (url.host.map { $0 + url.path } ?? url.path) + (url.query != nil ? " [query redacted]" : "")
    }

    static func signin(brand: String, authUser: Int, next: String?, settings: Settings) async {
        print("🔀 signin session-switch pre-check (read-only, ephemeral session)")
        print("================================================================\n")
        guard case let (nextURL, cookies)? = prepare(next, settings: settings) else { return }
        var components = URLComponents(string: settings.target.origin + "/signin")
        components?.queryItems = [
            ("action_handle_signin", "true"), ("pageid", brand), ("authuser", String(authUser)), ("feature", "playlist"), ("next", nextURL.absoluteString),
        ].map(URLQueryItem.init)
        guard let url = components?.url else { return print("❌ Could not build signin URL") }
        print("Switch endpoint: \(settings.target.origin)/signin?...&pageid=\(brand)&authuser=\(authUser)\nnext: \(Self.redacted(nextURL))\n")
        await Self.land(url, cookies: cookies, brand: brand, compact: false)
    }

    static func signinReal(next: String?, settings: Settings) async {
        print("🔀 signin session-switch pre-check — REAL server-issued URL (read-only)")
        print("======================================================================\n")
        guard case let (nextURL, cookies)? = prepare(next, settings: settings), let credentials = settings.credentials else { return }
        let found: (url: String, pageID: String)?
        do {
            let api = try await InnerTube.connect(settings, cookies: credentials.isUsable ? cookies : [])
            let (json, status) = try await api.json("account/accounts_list", [:], auth: credentials)
            guard status == 200 else { return print("❌ accounts_list HTTP \(status)") }
            found = Self.brandSignin(json)
        } catch {
            return print("❌ accounts_list error: \(error.localizedDescription)")
        }
        guard let found else { return print("❌ No brand accountSigninToken.signinUrl found (single-account login?).") }
        let absolute = found.url.hasPrefix("//") ? "https:" + found.url : (found.url.hasPrefix("/") ? "https://www.youtube.com" + found.url : found.url)
        guard var components = URLComponents(string: absolute) else { return print("❌ Could not parse signinUrl") }
        let items = (components.queryItems ?? []).filter { $0.name != "next" } + [URLQueryItem(name: "next", value: nextURL.absoluteString)]
        components.queryItems = items
        guard let url = components.url else { return print("❌ Could not rebuild signin URL") }
        print("Using server-issued /signin (params: \(items.map(\.name).sorted().joined(separator: ", ")))")
        print("brand pageId: \(found.pageID)\nnext: \(Self.redacted(nextURL))\n")
        await Self.land(url, cookies: cookies, brand: found.pageID, compact: true)
    }

    private static func prepare(_ next: String?, settings: Settings) -> (URL, [HTTPCookie])? {
        guard let url = URL(string: next ?? settings.target.origin + "/") else {
            print("❌ Invalid next URL: [redacted]")
            return nil
        }
        guard Self.isPageURL(url) else {
            print("❌ signin probe next URL must be an HTTPS YouTube page (music.youtube.com or www.youtube.com).")
            return nil
        }
        guard let cookies = settings.credentials?.cookies, !cookies.isEmpty else {
            print("❌ No app cookies found. Sign in to Kaset first.")
            return nil
        }
        return (url, cookies)
    }

    private static func land(_ url: URL, cookies: [HTTPCookie], brand: String, compact: Bool) async {
        do {
            let response = try await HTTP.get(url, cookies: cookies, redirects: .follow)
            guard let html = response.html else { return print("❌ HTTP \(response.status) — could not decode landed page") }
            print("✅ HTTP \(response.status), landed on \(response.url.map { ($0.host ?? "") + $0.path } ?? "(unknown)"), \(response.data.count) bytes\n")
            let identity = SessionIdentity(dataSyncID: InnerTube.configValue("DATASYNC_ID", in: html), expectedBrand: brand)
            print(identity.verdict(compact: compact).joined(separator: "\n"))
        } catch {
            print(compact ? "❌ Error: \(error.localizedDescription) — INCONCLUSIVE; defer to Stage 2."
                : "❌ Error: \(error.localizedDescription)\n→ INCONCLUSIVE; defer to Stage 2 live-WebView test.")
        }
    }

    static func brandSignin(_ json: JSON) -> (url: String, pageID: String)? {
        json.values("selectActiveIdentityEndpoint").lazy.compactMap { endpoint -> (String, String)? in
            let tokens = endpoint["supportedTokens"].array
            guard let url = tokens.compactMap({ $0["accountSigninToken", "signinUrl"].string }).last,
                  let page = tokens.compactMap({ $0["pageIdToken", "pageId"].string }).last
            else { return nil }
            return (url, page)
        }.first
    }
}
