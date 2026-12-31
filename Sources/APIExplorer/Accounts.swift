import Foundation

enum AccountSlot: Equatable, Sendable {
    case found(name: String, handle: String?)
    case unavailable
    case unknown(String)
    case transient(String)

    init?(status: Int) {
        switch status {
        case 200: return nil
        case 401, 403, 404: self = .unavailable
        case 408, 429, 500 ... 599: self = .transient("HTTP \(status)")
        default: self = .unknown("Unexpected HTTP \(status)")
        }
    }

    init(menu data: Data) {
        guard let json = try? JSON(data: data), case .object = json else {
            self = .unknown("Invalid or non-object JSON response")
            return
        }
        if json["error"].exists {
            switch json["error", "code"].int {
            case let code? where [401, 403, 404].contains(code): self = .unavailable
            case let code? where code == 408 || code == 429 || (500 ... 599).contains(code): self = .transient("API error \(code)")
            case let code?: self = .unknown("API error \(code)")
            case nil: self = .unknown("API error without status code")
            }
            return
        }
        let header = json["actions"][0]["openPopupAction", "popup", "multiPageMenuRenderer", "header", "activeAccountHeaderRenderer"]
        guard case .object = header else {
            self = .unknown("Unrecognized account_menu response shape")
            return
        }
        guard let name = header["accountName", "runs"][0]["text"].nonEmptyString else {
            self = .unknown("Missing or empty accountName in account_menu header")
            return
        }
        self = .found(name: name, handle: header["channelHandle", "runs"][0]["text"].string)
    }
}

struct AccountDiscovery: Equatable {
    struct Entry: Equatable {
        let index: Int
        let detail: String
        var handle: String?
    }

    var accounts: [Entry] = []
    var unknown: [Entry] = []
    var transient: [Entry] = []

    static func run(maxAttempts: Int = 10, probe: (Int) async -> AccountSlot) async -> AccountDiscovery {
        var outcome = AccountDiscovery()
        for index in 0 ..< maxAttempts {
            switch await probe(index) {
            case let .found(name, handle): outcome.accounts.append(Entry(index: index, detail: name, handle: handle))
            case .unavailable where !outcome.accounts.isEmpty: return outcome
            case .unavailable: break
            case let .unknown(reason): outcome.unknown.append(Entry(index: index, detail: reason))
            case let .transient(reason): outcome.transient.append(Entry(index: index, detail: reason))
            }
        }
        return outcome
    }
}

enum Accounts {
    static func status(_ settings: Settings) {
        print("🔐 Authentication Status\n========================\n")
        guard let credentials = settings.credentials else {
            print("❌ No cookies found\n\nTo enable authenticated API access:\n  1. Run a debug build of Kaset\n  2. Sign in to YouTube Music")
            return print("""
              3. The app will save cookies to one of:
                 Packaged: ~/Library/Containers/com.sertacozercan.Kaset.debug/Data/Library/Application Support/Kaset/
                 Unpackaged: ~/Library/Application Support/Kaset/
              4. Run this tool again
            """)
        }
        let matching = credentials.matching
        print("✅ Found \(credentials.cookies.count) cookies in app backup\n✅ \(matching.count) cookies match \(settings.target.host) domain\n")
        print("Auth cookies (youtube.com domain):")
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        for name in ["SAPISID", "__Secure-3PAPISID", "SID", "HSID", "SSID", "APISID", "__Secure-1PAPISID"] {
            guard let cookie = matching.first(where: { $0.name == name }) else {
                print("  ❌ \(name): not found")
                continue
            }
            let expired = cookie.expiresDate.map { $0 < Date() } ?? false
            let expiry = cookie.expiresDate.map(formatter.string(from:)) ?? (cookie.isSessionOnly ? "session-only" : "")
            print("  \(expired ? "⚠️ EXPIRED" : "✅") \(name): expires \(expiry)")
        }
        print()
        print(credentials.value("SAPISID", "__Secure-3PAPISID") != nil
            ? "✅ Can compute SAPISIDHASH for authenticated requests" : "❌ Cannot compute SAPISIDHASH - missing SAPISID cookie")
    }

    static func slots(_ settings: Settings) async {
        print("🔍 Discovering Accounts\n=======================\n")
        guard let credentials = settings.credentials else { return print("❌ No cookies found. Please sign in to Kaset first.") }
        let connection: Result<InnerTube, any Error>
        do {
            connection = try await .success(InnerTube.connect(settings, cookies: credentials.cookies))
        } catch let error as ResponseSizeLimitError {
            print("⚠️ Account discovery skipped: \(error.localizedDescription)")
            connection = .failure(error)
        } catch {
            connection = .failure(error)
        }
        let outcome = await AccountDiscovery.run { index in
            if settings.verbose {
                print("  Probing authuser=\(index)...")
            }
            let result = await Self.probe(connection, index: index, credentials: credentials, verbose: settings.verbose)
            if settings.verbose {
                print(Self.describe(result, index: index))
            }
            return result
        }
        Self.render(outcome)
    }

    private static func probe(_ connection: Result<InnerTube, any Error>, index: Int, credentials: Credentials, verbose: Bool) async -> AccountSlot {
        do {
            var request = try connection.get().prepare("account/account_menu", [:], auth: credentials)
            request.body["context"] = ["client": ["clientName": "WEB_REMIX", "clientVersion": "1.20241127.01.00"]]
            request.headers["X-Goog-AuthUser"] = request.headers["Cookie"] == nil ? nil : String(index)
            let response = try await InnerTube.post(request.url, headers: request.headers, body: request.data())
            guard let result = AccountSlot(status: response.status) else { return AccountSlot(menu: response.data) }
            if verbose, ![401, 403, 404].contains(response.status) {
                print("    HTTP \(response.status)")
            }
            return result
        } catch {
            if verbose, case .success = connection {
                print("    Error: \(error.localizedDescription)")
            }
            return .transient(error.localizedDescription)
        }
    }

    private static func describe(_ result: AccountSlot, index: Int) -> String {
        switch result {
        case let .found(name, _): "    ✅ Found: \(name)"
        case .unavailable: "    ❌ No account at index \(index)"
        case let .unknown(reason): "    ❓ Unrecognized response at index \(index): \(reason)"
        case let .transient(reason): "    ⚠️ Transient failure at index \(index): \(reason)"
        }
    }

    private static func render(_ outcome: AccountDiscovery) {
        print()
        if outcome.accounts.isEmpty {
            print("❌ No accounts found. Make sure you're signed in.")
        } else {
            print("📋 Found \(outcome.accounts.count) account(s):\n")
            for account in outcome.accounts {
                print("  \(account.index): \(account.detail)\(account.handle.map { " (\($0))" } ?? "")\(account.index == 0 ? " [Primary]" : " [Brand Account]")")
            }
            print("\n💡 Use --authuser N to make requests as a specific account")
            print("   Example: swift run api-explorer browse FEmusic_liked_playlists --authuser 1")
        }
        for (entries, title) in [(outcome.unknown, "❓ Unrecognized responses"), (outcome.transient, "⚠️ Transient failures")] where !entries.isEmpty {
            print("\n\(title) encountered on \(entries.count) slot(s):")
            entries.forEach { print("  authuser=\($0.index): \($0.detail)") }
        }
    }

    static func brands(_ settings: Settings) async {
        print("🔍 Discovering Brand Accounts\n=============================\n")
        guard let credentials = settings.credentials else { return print("❌ No cookies found. Please sign in to Kaset first.") }
        do {
            let api = try await InnerTube.connect(settings, cookies: credentials.isUsable ? credentials.cookies : [])
            let (json, status) = try await api.json("account/accounts_list", [:], auth: credentials)
            guard status == 200 else { return print("❌ HTTP \(status) - Failed to fetch accounts list") }
            let section = json["actions"][0]["getMultiPageMenuAction", "menu", "multiPageMenuRenderer", "sections"][0]["accountSectionListRenderer"]
            guard case let .array(items) = section["contents"][0]["accountItemSectionRenderer", "contents"] else {
                print("❌ Failed to parse accounts list response")
                if settings.verbose, let pretty = try? json.data(pretty: true) {
                    print("\nResponse structure:\n" + String(decoding: pretty, as: UTF8.self))
                }
                return
            }
            if let email = section["header", "googleAccountHeaderRenderer", "email", "runs"][0]["text"].string {
                print("📧 Google Account: \(email)\n")
            }
            Self.renderBrands(items.map { $0["accountItem"] }.filter { $0["accountName", "runs"][0]["text"].string != nil })
        } catch {
            print("❌ Error: \(error.localizedDescription)")
        }
    }

    private static func renderBrands(_ accounts: [JSON]) {
        guard !accounts.isEmpty else { return print("❌ No accounts found in response") }
        print("📋 Found \(accounts.count) account(s):\n")
        for (index, account) in accounts.enumerated() {
            let handle = account["channelHandle", "runs"][0]["text"].string.map { " (\($0))" } ?? ""
            let brand = account["serviceEndpoint", "selectActiveIdentityEndpoint", "supportedTokens"].array
                .lazy.compactMap { $0["pageIdToken", "pageId"].string }.first
            let name = account["accountName", "runs"][0]["text"].string ?? ""
            print("  \(index): \(name)\(handle)\(brand == nil ? " [Primary]" : " [Brand Account]")\(account["isSelected"].bool == true ? " ← current" : "")")
            brand.map { print("     Brand ID: \($0)") }
        }
        print("\n💡 To use a brand account, use the --brand flag with the Brand ID:")
        print("   Example: swift run api-explorer browse FEmusic_liked_playlists --brand <ID>\n")
        print("   This sets context.user.onBehalfOfUser in the request body,\n   which is required for brand account access.")
    }
}
