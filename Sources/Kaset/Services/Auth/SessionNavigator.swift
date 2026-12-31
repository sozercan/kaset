import Foundation

@MainActor
struct PrimaryAccountConfirmation {
    private let owner: String
    private let client: any YTMusicClientProtocol
    private let allowGuest: Bool

    init?(owner: String?, client: any YTMusicClientProtocol, allowGuest: Bool) {
        guard let owner else { return nil }
        self.owner = owner
        self.client = client
        self.allowGuest = allowGuest
    }

    func verify() async throws {
        try Task.checkCancellation()
        self.client.resetSessionStateForAccountSwitch()
        let response = try await self.client.fetchAccountsList(allowGuestMode: self.allowGuest)
        try Task.checkCancellation()
        guard response.selectedAccount?.isPrimary == true, AccountScopes.emailAliasID(response.googleEmail) == self.owner else {
            throw SessionSwitchError.identityNotApplied(expectedBrandId: nil)
        }
    }
}

@MainActor
final class SessionNavigator {
    private let webKitManager: (any WebKitManagerProtocol)?
    private var navigation: Task<Void, any Error>?

    init(webKitManager: (any WebKitManagerProtocol)?) {
        self.webKitManager = webKitManager
    }

    var isEnabled: Bool {
        self.webKitManager != nil && !UITestConfig.isUITestMode
    }

    func navigate(to signinURL: URL, brandId: String?, confirmation: PrimaryAccountConfirmation? = nil) async throws {
        guard let webKitManager else { return }
        try Task.checkCancellation()
        let previous = self.navigation
        previous?.cancel()
        let task = Task {
            _ = await previous?.result
            try Task.checkCancellation()
            try await webKitManager.switchSessionIdentity(to: signinURL, expectedBrandId: brandId, confirmation: confirmation)
        }
        self.navigation = task
        defer {
            if self.navigation == task {
                self.navigation = nil
            }
        }
        try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
    }

    func switchIdentity(to account: UserAccount, confirmation: PrimaryAccountConfirmation? = nil) async throws {
        if UITestConfig.isUITestMode, UITestConfig.environmentValue(for: UITestConfig.mockAccountSwitchFailKey) == "true" {
            throw YTMusicError.apiError(message: "Mock account switch failure", code: nil)
        }
        guard self.isEnabled else { return }
        guard let signinURL = account.signinURL else {
            throw SessionSwitchError.identityNotApplied(expectedBrandId: account.brandId)
        }
        try await self.navigate(to: signinURL, brandId: account.brandId, confirmation: account.isPrimary ? confirmation : nil)
    }

    func attempt(_ account: UserAccount) async -> Bool {
        guard let signinURL = account.signinURL else { return false }
        do {
            try await self.navigate(to: signinURL, brandId: account.brandId)
            return true
        } catch {
            DiagnosticsLogger.auth.error("Session identity navigation failed: \(error.localizedDescription)")
            return false
        }
    }

    func cancel() {
        self.navigation?.cancel()
    }

    func waitForCancellation() async {
        guard let navigation = self.navigation, navigation.isCancelled else { return }
        _ = await navigation.result
    }
}
