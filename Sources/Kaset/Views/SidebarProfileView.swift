import SwiftUI

struct SidebarProfileView: View {
    @Environment(AccountService.self) private var accountService
    @Environment(AuthService.self) private var authService

    @State private var showingAccountSwitcher = false

    var body: some View {
        Group {
            if self.authService.hasPersonalAccount {
                self.loggedInContent
            } else if self.authService.state.isLoggedIn {
                self.loggedInGuestContent
            } else {
                self.loggedOutContent
            }
        }
        .padding(.bottom, SidebarMetrics.gap)
        .sidebarListRow()
    }

    @ViewBuilder
    private var loggedInContent: some View {
        if let account = accountService.currentAccount {
            Button {
                self.showingAccountSwitcher = true
            } label: {
                SidebarProfileLabel(
                    title: account.name,
                    subtitle: account.handle,
                    showsSwitcher: self.accountService.hasBrandAccounts || self.authService.state.isLoggedIn
                ) { size in
                    self.avatarView(for: account, size: size)
                }
            }
            .buttonStyle(SidebarPressStyle())
            .accessibilityIdentifier(AccessibilityID.SidebarProfile.profileButton)
            .accessibilityLabel(self.profileAccessibilityLabel(for: account))
            .accessibilityHint(String(localized: "Double-tap to switch accounts or guest mode"))
            .popover(isPresented: self.$showingAccountSwitcher, arrowEdge: .bottom) {
                AccountSwitcherPopover()
                    .environment(self.authService)
                    .environment(self.accountService)
            }
        } else if self.accountService.isLoading {
            self.loadingStateView
        } else if self.accountService.lastError != nil {
            self.errorStateView
        } else {
            self.missingAccountContent
        }
    }

    private var missingAccountContent: some View {
        Button {
            Task {
                await self.accountService.fetchAccounts()
            }
        } label: {
            self.guestModeLabel(subtitle: String(localized: "Loading account…"))
        }
        .buttonStyle(SidebarPressStyle())
        .accessibilityIdentifier(AccessibilityID.SidebarProfile.loadingState)
        .accessibilityLabel(String(localized: "Loading account"))
        .accessibilityHint(String(localized: "Double-tap to retry loading accounts"))
    }

    private var loadingStateView: some View {
        SidebarProfileLabel(title: "Account name", subtitle: "@handle") { _ in
            Circle().fill(.quaternary)
        }
        .redacted(reason: .placeholder)
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(localized: "Loading account"))
        .accessibilityIdentifier(AccessibilityID.SidebarProfile.loadingState)
    }

    private var errorStateView: some View {
        Button {
            Task {
                self.accountService.clearError()
                await self.accountService.fetchAccounts()
            }
        } label: {
            SidebarProfileLabel(
                title: String(localized: "Failed to load"),
                subtitle: String(localized: "Tap to retry"),
                wrapsSubtitle: true
            ) { size in
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: size * 0.7))
                    .foregroundStyle(.orange)
            }
        }
        .buttonStyle(SidebarPressStyle())
        .accessibilityIdentifier(AccessibilityID.SidebarProfile.errorState)
        .accessibilityLabel(String(localized: "Failed to load accounts"))
        .accessibilityHint(String(localized: "Double-tap to retry"))
    }

    private var loggedInGuestContent: some View {
        Button {
            self.showingAccountSwitcher = true
        } label: {
            self.guestModeLabel(subtitle: String(localized: "Switch back to your account"))
        }
        .buttonStyle(SidebarPressStyle())
        .accessibilityIdentifier(AccessibilityID.SidebarProfile.profileButton)
        .accessibilityLabel(String(localized: "Guest mode. Switch back to your account."))
        .popover(isPresented: self.$showingAccountSwitcher, arrowEdge: .bottom) {
            AccountSwitcherPopover()
                .environment(self.authService)
                .environment(self.accountService)
        }
    }

    private var loggedOutContent: some View {
        Button {
            self.authService.startLogin()
        } label: {
            self.guestModeLabel(subtitle: String(localized: "Sign in for your library"))
        }
        .buttonStyle(SidebarPressStyle())
        .accessibilityIdentifier(AccessibilityID.SidebarProfile.loggedOutState)
        .accessibilityLabel(String(localized: "Guest mode. Sign in for your library."))
    }

    private func guestModeLabel(subtitle: String) -> some View {
        SidebarProfileLabel(title: String(localized: "Guest Mode"), subtitle: subtitle, wrapsSubtitle: true) { _ in
            Image(systemName: "person.crop.circle")
                .resizable()
                .scaledToFit()
                .fontWeight(.light)
                .foregroundStyle(.artworkSecondary)
        }
    }

    @ViewBuilder
    private func avatarView(for account: UserAccount, size: CGFloat) -> some View {
        if let thumbnailURL = account.thumbnailURL {
            CachedAsyncImage(url: thumbnailURL, targetSize: CGSize(width: size, height: size)) { image in
                image
                    .resizable()
                    .scaledToFill()
            } placeholder: {
                self.avatarPlaceholder(size: size)
            }
            .clipShape(.circle)
        } else {
            self.avatarPlaceholder(size: size)
        }
    }

    private func avatarPlaceholder(size: CGFloat) -> some View {
        Circle()
            .fill(.quaternary)
            .overlay {
                Image(systemName: "person.fill")
                    .font(.system(size: size / 2))
                    .foregroundStyle(.artworkTertiary)
            }
    }

    private func profileAccessibilityLabel(for account: UserAccount) -> String {
        var label = "Profile: \(account.name)"
        if let handle = account.handle {
            label += ", \(handle)"
        }
        if self.accountService.hasBrandAccounts {
            label += ". Multiple accounts available."
        }
        return label
    }
}

private struct SidebarProfileLabel<Avatar: View>: View {
    let title: String
    let subtitle: String?
    var showsSwitcher = false
    var wrapsSubtitle = false
    @ViewBuilder let avatar: (CGFloat) -> Avatar

    @Environment(\.sidebarRowSize) private var rowSize
    @State private var isHovering = false

    var body: some View {
        let metrics = SidebarMetrics(self.rowSize)
        let subtitleSize = max(metrics.textSize - 2, 10)
        let avatarSize = metrics.textSize + subtitleSize + 7
        HStack(spacing: 10) {
            self.avatar(avatarSize)
                .frame(width: avatarSize, height: avatarSize)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(self.title)
                    .font(.system(size: metrics.textSize, weight: .medium))
                    .foregroundStyle(.artworkPrimary)
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: subtitleSize))
                        .foregroundStyle(.sidebarCaption)
                        .lineLimit(self.wrapsSubtitle ? 2 : 1)
                }
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            if self.showsSwitcher {
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(self.isHovering ? .artworkPrimary : .artworkTertiary)
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, SidebarMetrics.gap + 2)
        .contentShape(Rectangle())
        .onHover { self.isHovering = $0 }
    }
}

extension AccessibilityID {
    enum SidebarProfile {
        static let container = "sidebarProfile"
        static let profileButton = "sidebarProfile.profileButton"
        static let loadingState = "sidebarProfile.loading"
        static let errorState = "sidebarProfile.error"
        static let loggedOutState = "sidebarProfile.loggedOut"
    }
}

#Preview("With Account") {
    let authService = AuthService()
    let ytMusicClient = YTMusicClient(authService: authService)
    let accountService = AccountService(ytMusicClient: ytMusicClient, authService: authService)

    SidebarProfileView()
        .environment(accountService)
        .environment(authService)
        .frame(width: 220)
        .padding()
}

#Preview("Logged Out") {
    let authService = AuthService()
    let ytMusicClient = YTMusicClient(authService: authService)
    let accountService = AccountService(ytMusicClient: ytMusicClient, authService: authService)

    SidebarProfileView()
        .environment(accountService)
        .environment(authService)
        .frame(width: 220)
        .padding()
}
