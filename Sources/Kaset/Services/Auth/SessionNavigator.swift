import Foundation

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

    func navigate(to signinURL: URL, brandId: String?) async throws {
        guard let webKitManager else { return }
        await self.cancel()
        try Task.checkCancellation()
        let task = Task { try await webKitManager.switchSessionIdentity(to: signinURL, expectedBrandId: brandId) }
        self.navigation = task
        defer {
            if self.navigation == task {
                self.navigation = nil
            }
        }
        try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
    }

    func switchIdentity(to account: UserAccount) async throws {
        if UITestConfig.isUITestMode, UITestConfig.environmentValue(for: UITestConfig.mockAccountSwitchFailKey) == "true" {
            throw YTMusicError.apiError(message: "Mock account switch failure", code: nil)
        }
        guard self.isEnabled else { return }
        guard let signinURL = account.signinURL else {
            throw SessionSwitchError.identityNotApplied(expectedBrandId: account.brandId)
        }
        try await self.navigate(to: signinURL, brandId: account.brandId)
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

    func cancel() async {
        let navigation = self.navigation
        self.navigation = nil
        navigation?.cancel()
        _ = try? await navigation?.value
    }
}
