import SwiftUI

struct SignInRequiredView: View {
    let title: String
    let message: String

    @Environment(AuthService.self) private var authService
    @Environment(AccountService.self) private var accountService

    var body: some View {
        let shouldExitGuestMode = self.authService.state.isLoggedIn && self.authService.isGuestModeEnabled

        VStack(spacing: 16) {
            Image(systemName: "person.crop.circle.badge.exclamationmark").windowFont(size: 48).foregroundStyle(.artworkSecondary)
            VStack(spacing: 6) {
                Text(self.title).windowFont(.title3, weight: .semibold)
                Text(self.message)
                    .windowFont(.subheadline)
                    .foregroundStyle(.artworkSecondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 360)
            }

            Button {
                if shouldExitGuestMode {
                    Task { await self.authService.exitGuestMode(activeAccountID: self.accountService.currentAccount?.id) }
                } else {
                    self.authService.startLogin()
                }
            } label: {
                Text(shouldExitGuestMode ? String(localized: "Exit Guest Mode") : String(localized: "Sign In"))
                    .windowFont(.headline)
                    .frame(minWidth: 140)
            }
            .compatGlassProminentButton()
            .controlSize(.large)
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
