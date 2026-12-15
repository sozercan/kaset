import Foundation
import Testing
@testable import Kaset

struct UserAccountTests {
    @Test func primaryAccountHasNilBrandId() {
        let account = MockUserAccountData.primaryAccount

        #expect(account.brandId == nil)
        #expect(account.isPrimary == true)
        #expect(account.id == "primary")
        #expect(account.typeLabel == "Personal")
    }

    @Test func brandAccountHasBrandId() {
        let account = MockUserAccountData.brandAccount

        #expect(account.brandId == "123456789012345678901")
        #expect(account.isPrimary == false)
        #expect(account.id == "123456789012345678901")
        #expect(account.typeLabel == "Brand")
    }

    @Test func factoryMethodCreatesPrimaryAccount() {
        let account = UserAccount.from(
            name: "Factory User",
            handle: "@factoryuser",
            brandId: nil,
            thumbnailURL: URL(string: "https://example.com/avatar.jpg"),
            isSelected: true
        )

        #expect(account.id == "primary")
        #expect(account.name == "Factory User")
        #expect(account.handle == "@factoryuser")
        #expect(account.brandId == nil)
        #expect(account.isPrimary == true)
        #expect(account.isSelected == true)
        #expect(account.thumbnailURL?.absoluteString == "https://example.com/avatar.jpg")
    }

    @Test func factoryMethodCreatesBrandAccount() {
        let brandId = "987654321098765432109"
        let account = UserAccount.from(
            name: "Factory Brand",
            handle: "@factorybrand",
            brandId: brandId,
            thumbnailURL: URL(string: "https://example.com/brand.jpg"),
            isSelected: false
        )

        #expect(account.id == brandId)
        #expect(account.name == "Factory Brand")
        #expect(account.handle == "@factorybrand")
        #expect(account.brandId == brandId)
        #expect(account.isPrimary == false)
        #expect(account.isSelected == false)
    }

    @Test func accountEqualitySameAccounts() {
        let account1 = MockUserAccountData.primaryAccount
        let account2 = MockUserAccountData.primaryAccount

        #expect(account1 == account2)
    }

    @Test func accountEqualityDifferentAccounts() {
        let account1 = MockUserAccountData.primaryAccount
        let account2 = MockUserAccountData.brandAccount

        #expect(account1 != account2)
    }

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

    @Test func accountHashabilityInSet() {
        let account1 = MockUserAccountData.primaryAccount
        let account2 = MockUserAccountData.primaryAccount
        let account3 = MockUserAccountData.brandAccount

        var set = Set<UserAccount>()
        set.insert(account1)
        set.insert(account2)
        set.insert(account3)

        #expect(set.count == 2)
    }

    @Test func accountWithAllNilOptionals() {
        let account = UserAccount.from(
            name: "Minimal User",
            handle: nil,
            brandId: nil,
            thumbnailURL: nil,
            isSelected: false
        )

        #expect(account.name == "Minimal User")
        #expect(account.handle == nil)
        #expect(account.brandId == nil)
        #expect(account.thumbnailURL == nil)
        #expect(account.id == "primary")
        #expect(account.isPrimary == true)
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
