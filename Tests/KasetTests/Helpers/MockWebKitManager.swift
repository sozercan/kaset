import Foundation
@testable import Kaset

@MainActor
final class MockWebKitManager: WebKitManagerProtocol {
    var sapisidValue: String?
    var getSAPISIDGate: (@Sendable () async -> Void)?
    var waitForInitialCookieRestoreResult = CookieRestoreResult.ready
    var invalidateResult = true
    var clearAllDataResult = true
    var clearAllDataGate: (@Sendable () async -> Void)?
    var beginLoginResult = true
    var beginLoginGate: (@Sendable () async -> Void)?
    var loginSessionValue: String? = "candidate-session"
    var readyLoginSessionGate: (@Sendable () async -> Void)?
    var commitLoginResult = true
    var cancelLoginResult = true
    var switchErrors: [(any Error)?] = []
    var switchGate: (@Sendable () async -> Void)?
    private(set) var calls: [String] = []
    private(set) var switchedBrandIds: [String?] = []

    func getSAPISID() async -> String? {
        await self.getSAPISIDGate?()
        return self.sapisidValue
    }

    func waitForInitialCookieRestore() async -> CookieRestoreResult {
        self.waitForInitialCookieRestoreResult
    }

    func invalidateAuthCookieRestoration() async -> Bool {
        self.calls.append("invalidate")
        return self.invalidateResult
    }

    func clearAllData() async -> Bool {
        self.calls.append("clearAllData")
        await self.clearAllDataGate?()
        if self.clearAllDataResult {
            self.sapisidValue = nil
        }
        return self.clearAllDataResult
    }

    func beginLogin(clearingSession: Bool) async -> Bool {
        self.calls.append(clearingSession ? "beginLogin(clearing)" : "beginLogin")
        await self.beginLoginGate?()
        return self.beginLoginResult
    }

    func readyLoginSession() async -> String? {
        await self.readyLoginSessionGate?()
        return self.loginSessionValue
    }

    func commitLogin() async -> String? {
        self.calls.append("commitLogin")
        guard self.commitLoginResult, let loginSessionValue else { return nil }
        self.sapisidValue = loginSessionValue
        return loginSessionValue
    }

    func cancelLogin() async -> Bool {
        self.calls.append("cancelLogin")
        return self.cancelLoginResult
    }

    private(set) var confirmationAllowed: [Bool] = []

    func switchSessionIdentity(to _: URL, expectedBrandId: String?, confirmation: PrimaryAccountConfirmation?) async throws {
        self.confirmationAllowed.append(confirmation != nil)
        self.switchedBrandIds.append(expectedBrandId)
        await self.switchGate?()
        if !self.switchErrors.isEmpty, let error = self.switchErrors.removeFirst() {
            throw error
        }
    }
}
