import Foundation
import Testing
@testable import Kaset

struct UserAccountTests {
    @Test func accountEqualityDifferentSelectionState() {
        let account1 = UserAccount.from(
            name: "Test User",
            handle: "@testuser",
            brandId: nil,
            thumbnailURL: URL(string: "https://example.com/avatar.jpg"),
            isSelected: true
        )
        let account2 = UserAccount.from(
            name: "Test User",
            handle: "@testuser",
            brandId: nil,
            thumbnailURL: URL(string: "https://example.com/avatar.jpg"),
            isSelected: false
        )

        #expect(account1 == account2)
    }

    @Test func accountEqualityDifferentNames() {
        let account1 = UserAccount.from(
            name: "User A",
            handle: "@testuser",
            brandId: nil,
            thumbnailURL: nil,
            isSelected: false
        )
        let account2 = UserAccount.from(
            name: "User B",
            handle: "@testuser",
            brandId: nil,
            thumbnailURL: nil,
            isSelected: false
        )

        #expect(account1 != account2)
    }

    @Test func cacheIdentityDistinguishesPrimaryAccounts() {
        let first = UserAccount.from(
            name: "First User",
            handle: "@first",
            brandId: nil,
            thumbnailURL: nil,
            isSelected: true
        )
        let second = UserAccount.from(
            name: "Second User",
            handle: "@second",
            brandId: nil,
            thumbnailURL: nil,
            isSelected: true
        )

        #expect(first.id == "primary")
        #expect(second.id == "primary")
        #expect(first.cacheIdentity != second.cacheIdentity)
    }
}

enum MockUserAccountData {
    static var primaryAccount: UserAccount {
        UserAccount.from(
            name: "Test User",
            handle: "@testuser",
            brandId: nil,
            thumbnailURL: URL(string: "https://example.com/avatar.jpg"),
            isSelected: true
        )
    }

    static var brandAccount: UserAccount {
        UserAccount.from(
            name: "Brand Account",
            handle: "@brandaccount",
            brandId: "123456789012345678901",
            thumbnailURL: URL(string: "https://example.com/brand-avatar.jpg"),
            isSelected: false
        )
    }

    static var brandAccountWithSigninURL: UserAccount {
        UserAccount.from(
            name: "Brand Account",
            handle: "@brandaccount",
            brandId: "123456789012345678901",
            thumbnailURL: URL(string: "https://example.com/brand-avatar.jpg"),
            isSelected: false,
            signinURL: URL(string: "https://www.youtube.com/signin?pageid=123456789012345678901&authuser=0&next=%2F")
        )
    }

    static var selectedBrandAccount: UserAccount {
        UserAccount.from(
            name: "Selected Brand",
            handle: "@selectedbrand",
            brandId: "999888777666555444333",
            thumbnailURL: URL(string: "https://example.com/selected-brand.jpg"),
            isSelected: true
        )
    }

    static var minimalAccount: UserAccount {
        UserAccount.from(
            name: "Minimal User",
            handle: nil,
            brandId: nil,
            thumbnailURL: nil,
            isSelected: false
        )
    }
}
