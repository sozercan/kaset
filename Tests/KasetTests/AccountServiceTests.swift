import Foundation
import Testing
@testable import Kaset

@Suite(.serialized, .tags(.service))
@MainActor
struct AccountServiceTests {
    struct Services {
        let account: AccountService
        let auth: AuthService
        let client: MockYTMusicClient
        let webKit: MockWebKitManager
    }

    private static let primary = MockUserAccountData.primaryAccount
    private static let brand = MockUserAccountData.brandAccountWithSigninURL

    @Test func fetchResolvesSelectedAccount() async {
        let services = await Self.makeServices(accounts: [Self.primary, Self.brand])

        await services.account.fetchAccounts()

        #expect(services.account.accounts == [Self.primary, Self.brand])
        #expect(services.account.currentAccount == Self.primary)
        #expect(services.account.hasBrandAccounts)
        #expect(services.account.didCompleteAccountResolution)
        #expect(services.account.currentAccountScopeID != nil)
        #expect(SongLikeStatusManager.shared.activeAccountID == Self.primary.id)
    }

    @Test func emptyAccountListExpiresSession() async {
        let services = await Self.makeServices(accounts: [])

        await services.account.fetchAccounts()

        #expect(services.auth.needsReauth)
        #expect(!services.account.didCompleteAccountResolution)
    }

    @Test func fetchFailureIsReported() async {
        let services = await Self.makeServices(accounts: [Self.primary])
        services.client.shouldThrowError = YTMusicError.apiError(message: "mock failure", code: nil)

        await services.account.fetchAccounts()

        #expect(services.account.lastError != nil)
        #expect(services.account.lastErrorWasFetch)
        #expect(services.account.didCompleteAccountResolution)
        #expect(services.account.currentAccount == nil)
    }

    @Test func identityChangeResetsAccounts() async {
        let services = await Self.makeServices(accounts: [Self.primary])
        await services.account.fetchAccounts()

        services.auth.sessionExpired()
        services.account.authenticationIdentityDidChange()

        #expect(services.account.accounts.isEmpty)
        #expect(!services.account.didCompleteAccountResolution)
    }

    @Test func restoredBrandAccountPinsSessionIdentity() async {
        let services = await Self.makeServices(accounts: [Self.primary, Self.brand])
        UserDefaults.standard.set(Self.brand.id, forKey: "selectedBrandId")

        await services.account.fetchAccounts()
        await services.account.waitForSessionPin()

        #expect(services.account.currentAccount == Self.brand)
        #expect(services.account.verifiedAccountId == Self.brand.id)
        #expect(services.webKit.switchedBrandIds == [Self.brand.brandId])
    }

    @Test func failedPinFallsBackToPrimary() async {
        let services = await Self.makeServices(accounts: [Self.primary, Self.brand])
        UserDefaults.standard.set(Self.brand.id, forKey: "selectedBrandId")
        services.webKit.switchErrors = [SessionSwitchError.timedOut]

        await services.account.fetchAccounts()
        await services.account.waitForSessionPin()

        #expect(services.account.currentAccount == Self.primary)
        #expect(services.account.lastError != nil)
        #expect(UserDefaults.standard.string(forKey: "selectedBrandId") == Self.primary.id)
    }

    @Test func switchNavigatesAndPersistsSelection() async throws {
        let services = await Self.makeServices(accounts: [Self.primary, Self.brand])
        await services.account.fetchAccounts()

        try await services.account.switchAccount(to: Self.brand)

        #expect(services.account.currentAccount == Self.brand)
        #expect(services.account.verifiedAccountId == Self.brand.id)
        #expect(services.webKit.switchedBrandIds == [Self.brand.brandId])
        #expect(services.client.resetSessionStateForAccountSwitchCalled)
        #expect(UserDefaults.standard.string(forKey: "selectedBrandId") == Self.brand.id)
    }

    @Test func failedSwitchRollsBackToPreviousAccount() async {
        let services = await Self.makeServices(accounts: [Self.primary, Self.brand])
        await services.account.fetchAccounts()
        services.webKit.switchErrors = [SessionSwitchError.timedOut]

        await #expect(throws: SessionSwitchError.self) {
            try await services.account.switchAccount(to: Self.brand)
        }

        #expect(services.account.currentAccount == Self.primary)
        #expect(services.account.lastError != nil)
        #expect(!services.account.lastErrorWasFetch)
        #expect(UserDefaults.standard.string(forKey: "selectedBrandId") == nil)
    }

    @Test func switchFromGuestModeExitsGuestMode() async throws {
        let services = await Self.makeServices(accounts: [Self.primary, Self.brand])
        await services.account.fetchAccounts()
        await services.auth.enterGuestMode()

        try await services.account.switchAccount(to: Self.brand)

        #expect(!services.auth.isGuestModeEnabled)
        #expect(services.account.currentAccount == Self.brand)
    }

    @Test func favoritesScopeFollowsOwnerEmail() async throws {
        let services = await Self.makeServices(accounts: [Self.primary], email: nil)
        await services.account.fetchAccounts()
        let contentScope = try #require(services.account.currentAccountScopeID)
        #expect(services.account.currentFavoritesScopeID == nil)

        services.client.accountsListResponse = AccountsListResponse(googleEmail: "owner@example.test", accounts: [Self.primary])
        await services.account.fetchAccounts()
        let ownerScope = try #require(services.account.currentFavoritesScopeID)
        #expect(services.account.currentAccountScopeID == contentScope)

        services.client.accountsListResponse = AccountsListResponse(googleEmail: "different@example.test", accounts: [Self.primary])
        await services.account.fetchAccounts()
        #expect(services.account.currentFavoritesScopeID == nil)
        #expect(services.account.currentAccountScopeID != contentScope)

        services.client.accountsListResponse = AccountsListResponse(googleEmail: "owner@example.test", accounts: [Self.primary])
        await services.account.fetchAccounts()
        #expect(services.account.currentFavoritesScopeID == ownerScope)
    }

    @Test func clearAccountsForgetsSelection() async {
        let services = await Self.makeServices(accounts: [Self.primary, Self.brand])
        UserDefaults.standard.set(Self.brand.id, forKey: "selectedBrandId")

        services.account.clearAccounts()

        #expect(UserDefaults.standard.string(forKey: "selectedBrandId") == nil)
        #expect(services.account.currentAccount == nil)
    }

    private static func makeServices(accounts: [UserAccount], email: String? = "test@example.test") async -> Services {
        UserDefaults.standard.removeObject(forKey: "selectedBrandId")
        let webKit = MockWebKitManager()
        webKit.sapisidValue = "mock-sapisid"
        let auth = AuthService(webKitManager: webKit)
        await auth.checkLoginStatus()
        let client = MockYTMusicClient()
        client.accountsListResponse = AccountsListResponse(googleEmail: email, accounts: accounts)
        let account = AccountService(ytMusicClient: client, authService: auth, webKitManager: webKit)
        SongLikeStatusManager.shared.clearCache()
        return Services(account: account, auth: auth, client: client, webKit: webKit)
    }
}
