import Foundation

public struct AccountsListResponse: Sendable {
    public let googleEmail: String?

    public let accounts: [UserAccount]

    public let selectedAccountID: String?

    public var selectedAccount: UserAccount? {
        self.accounts.first { $0.id == self.selectedAccountID }
    }

    public init(googleEmail: String?, accounts: [UserAccount], selectedAccountID: String?) {
        self.googleEmail = googleEmail
        self.accounts = accounts
        self.selectedAccountID = selectedAccountID
    }
}
