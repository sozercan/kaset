import Foundation

enum AccountsListParser {
    private static let logger = DiagnosticsLogger.api

    static func parse(_ json: JSON) -> AccountsListResponse {
        let sections = json["actions"][0]["getMultiPageMenuAction", "menu", "multiPageMenuRenderer", "sections"]
        guard case .array = sections else {
            self.logger.debug("AccountsListParser: Failed to navigate to sections. Top keys: \(json.object.keys.sorted())")
            return AccountsListResponse(googleEmail: nil, accounts: [], selectedAccountID: nil)
        }
        let renderers = sections.array.map { $0["accountSectionListRenderer"] }.filter(\.exists)
        let googleEmail = renderers.lazy.compactMap { $0["header", "googleAccountHeaderRenderer", "email", "runs"][0]["text"].string }.first
        let items = renderers.flatMap { renderer in
            renderer["contents"].array.flatMap { $0["accountItemSectionRenderer", "contents"].array.map { $0["accountItem"] } }
        }
        let accounts = items.compactMap(Self.parseAccountItem)
        let selected = items.filter { $0["isSelected"].bool == true }.lazy.compactMap(Self.parseAccountItem).first
        self.logger.debug("AccountsListParser: Parsed \(accounts.count) accounts")
        return AccountsListResponse(googleEmail: googleEmail, accounts: accounts, selectedAccountID: selected?.id)
    }

    private static func parseAccountItem(_ accountItem: JSON) -> UserAccount? {
        guard accountItem.exists else { return nil }
        guard let name = accountItem["accountName", "runs"][0]["text"].string, !name.isEmpty else {
            self.logger.debug("AccountsListParser: Missing account name")
            return nil
        }
        let tokens = accountItem["serviceEndpoint", "selectActiveIdentityEndpoint", "supportedTokens"].array
        return UserAccount.from(
            name: name,
            handle: accountItem["channelHandle", "runs"][0]["text"].string,
            brandId: tokens.lazy.compactMap { $0["pageIdToken", "pageId"].string }.first,
            thumbnailURL: accountItem["accountPhoto", "thumbnails"].array.last?["url"].string
                .flatMap { URL(string: ParsingHelpers.normalizeURL($0)) },
            signinURL: tokens.lazy.compactMap { $0["accountSigninToken", "signinUrl"].string.flatMap { Self.resolveSigninURL($0) } }.first
        )
    }

    static func resolveSigninURL(_ urlString: String, origin: String = "https://www.youtube.com") -> URL? {
        let resolvedURL: URL? = if urlString.hasPrefix("http://") || urlString.hasPrefix("https://") {
            URL(string: urlString)
        } else if urlString.hasPrefix("//") {
            URL(string: "https:" + urlString)
        } else if urlString.hasPrefix("/") {
            URL(string: urlString, relativeTo: URL(string: origin))?.absoluteURL
        } else {
            URL(string: urlString)
        }
        guard let resolvedURL, Self.isAllowedSigninURL(resolvedURL) else { return nil }
        return resolvedURL
    }

    static func isAllowedSigninURL(_ url: URL) -> Bool {
        url.scheme?.lowercased() == "https" &&
            url.host?.lowercased() == "www.youtube.com" &&
            url.path == "/signin"
    }
}
