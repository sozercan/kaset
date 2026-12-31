import Foundation

public struct AccountsListResponse: Sendable {
    public let googleEmail: String?

    public let accounts: [UserAccount]

    var primaryOwnerEmail: String?

    public var selectedAccount: UserAccount? {
        self.accounts.first(where: \.isSelected)
    }

    public init(googleEmail: String?, accounts: [UserAccount]) {
        self.googleEmail = googleEmail
        self.primaryOwnerEmail = googleEmail
        self.accounts = accounts
    }
}
