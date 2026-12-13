import Foundation
import Testing
@testable import Kaset

struct AccountsListParserTests {
    @Test(arguments: [JSON.object([:]), ["someOtherKey": "value"], ["actions": []]])
    func malformedResponsesParseEmpty(json: JSON) {
        let result = AccountsListParser.parse(json)
        #expect(result.accounts.isEmpty)
        #expect(result.googleEmail == nil)
        #expect(result.selectedAccount == nil)
    }

    @Test func parsesPrimaryAndBrandAccounts() {
        let result = AccountsListParser.parse(Self.response(email: "test@example.com", items: [
            Self.item(name: "Test User", handle: "@testuser", selected: true, thumbnail: "https://example.com/avatar.jpg"),
            Self.item(name: "Brand Account", handle: "@brandaccount", brandId: "111111111111111111111", signinURL: "/signin?pageid=111111111111111111111&authuser=0"),
        ]))

        #expect(result.googleEmail == "test@example.com")
        #expect(result.accounts.map(\.id) == ["primary", "111111111111111111111"])
        let primary = result.accounts[0]
        #expect(primary.isPrimary && primary.isSelected && primary.typeLabel == "Personal")
        #expect(primary.handle == "@testuser")
        #expect(primary.thumbnailURL?.absoluteString == "https://example.com/avatar.jpg")
        let brand = result.accounts[1]
        #expect(!brand.isPrimary && !brand.isSelected && brand.typeLabel == "Brand")
        #expect(brand.signinURL?.host == "www.youtube.com")
        #expect(brand.signinURL?.query?.contains("pageid=111111111111111111111") == true)
        #expect(result.selectedAccount == primary)
    }

    @Test func toleratesMissingOptionalFieldsAndSkipsNamelessAccounts() {
        let result = AccountsListParser.parse(Self.response(email: nil, items: [
            Self.item(name: "No Handle User"),
            Self.item(name: ""),
        ]))

        #expect(result.googleEmail == nil)
        #expect(result.accounts.count == 1)
        #expect(result.accounts[0].handle == nil)
        #expect(result.accounts[0].thumbnailURL == nil)
        #expect(result.accounts[0].signinURL == nil)
        #expect(result.accounts[0].isSelected == false)
    }

    @Test(arguments: [
        ("/signin?action_handle_signin=true&pageid=123&authuser=0", true),
        ("//www.youtube.com/signin?pageid=123", true),
        ("https://www.youtube.com/signin?pageid=123", true),
        ("http://www.youtube.com/signin?pageid=123", false),
        ("https://example.com/signin?pageid=123", false),
        ("https://www.youtube.com/watch?v=abc", false),
    ])
    func resolvesOnlyYouTubeSigninURLs(input: String, isAllowed: Bool) {
        let url = AccountsListParser.resolveSigninURL(input)
        #expect((url != nil) == isAllowed)
        if isAllowed {
            #expect(url?.scheme == "https")
            #expect(url?.host == "www.youtube.com")
            #expect(url?.path == "/signin")
        }
    }

    private static func response(email: String?, items: [JSON]) -> JSON {
        let header: JSON = email.map { ["googleAccountHeaderRenderer": ["email": Self.runs($0)]] } ?? [:]
        let section: JSON = ["accountSectionListRenderer": [
            "header": header,
            "contents": [["accountItemSectionRenderer": ["contents": .array(items)]]],
        ]]
        return ["actions": [["getMultiPageMenuAction": ["menu": ["multiPageMenuRenderer": ["sections": [section]]]]]]]
    }

    private static func item(
        name: String,
        handle: String? = nil,
        brandId: String? = nil,
        selected: Bool = false,
        thumbnail: String? = nil,
        signinURL: String? = nil
    ) -> JSON {
        var tokens: [JSON] = []
        if let brandId {
            tokens.append(["pageIdToken": ["pageId": .string(brandId)]])
        }
        if let signinURL {
            tokens.append(["accountSigninToken": ["signinUrl": .string(signinURL)]])
        }
        var item: [String: JSON] = [
            "accountName": Self.runs(name),
            "isSelected": .bool(selected),
            "serviceEndpoint": ["selectActiveIdentityEndpoint": ["supportedTokens": .array(tokens)]],
        ]
        item["channelHandle"] = handle.map(Self.runs)
        item["accountPhoto"] = thumbnail.map { ["thumbnails": [["url": .string($0)]]] }
        return ["accountItem": .object(item)]
    }

    private static func runs(_ text: String) -> JSON {
        ["runs": [["text": .string(text)]]]
    }
}
