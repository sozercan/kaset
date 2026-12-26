import SwiftUI

struct LoginSheet: View {
    @Environment(AuthService.self) private var authService
    @Environment(AccountService.self) private var accountService
    @Environment(WebKitManager.self) private var webKitManager
    @Environment(\.dismiss) private var dismiss

    @State private var preparedAttempt: UUID?
    @State private var lastAttempt: UUID?
    @State private var isCheckingLogin = false
    @State private var isRecovering = false
    @State private var signOutFailurePresented = false

    private enum Recovery {
        case unreadable, cleanup
    }

    private var recovery: Recovery? {
        switch self.authService.settled {
        case .restoreUnavailable: .unreadable
        case .cleanupRequired: .cleanup
        case .initializing, .signedOut, .signingIn, .signedIn: nil
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            self.headerView
            Divider()
            if let recovery = self.recovery {
                self.loginRecoveryView(recovery)
            } else if let attempt = self.preparedAttempt, attempt == self.authService.loginAttemptID {
                LoginWebView(onNavigationToYouTubeMusic: { self.checkLogin() })
            } else {
                ProgressView()
                    .controlSize(.regular)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(width: 500, height: 650)
        .alert(String(localized: "Sign Out Incomplete"), isPresented: self.$signOutFailurePresented) {
            Button(String(localized: "Retry")) { self.signOutForRecovery() }
            Button(String(localized: "OK"), role: .cancel) { self.signOutFailurePresented = false }
        } message: {
            Text(
                "Kaset could not remove saved sign-in data. Try signing out again before quitting.",
                comment: "Sign-out durable storage failure message"
            )
        }
        .onChange(of: self.webKitManager.cookiesDidChange) { _, _ in self.checkLogin() }
        .onChange(of: self.authService.loginAttemptID) { _, attempt in
            if attempt == nil, self.lastAttempt != nil, self.recovery == nil, !self.isRecovering {
                self.dismiss()
            }
        }
        .onAppear {
            switch self.authService.phase {
            case .restoreUnavailable, .signedOut(.sessionLost): self.authService.startLogin()
            case .initializing, .cleanupRequired, .signedOut, .signingIn, .signedIn: break
            }
        }
        .task(id: self.authService.loginAttemptID) { await self.runLogin() }
        .onDisappear { self.authService.cancelLoginIfNeeded(attempt: self.lastAttempt) }
    }

    private func loginRecoveryView(_ recovery: Recovery) -> some View {
        let isUnavailable = recovery == .unreadable
        return VStack(spacing: 16) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 32))
                .foregroundStyle(.orange)
                .accessibilityHidden(true)
            Text(isUnavailable
                ? String(localized: "Sign-In Temporarily Unavailable")
                : String(localized: "Sign-In Cleanup Required"))
                .font(.headline)
            Text(isUnavailable
                ? String(localized: "Kaset could not read saved sign-in data. Retry to restore your session.")
                : String(localized: "Kaset could not safely clear saved sign-in data. Retry before signing in again.", comment: "Failed login cleanup explanation"))
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 340)
            Button {
                self.retryLoginRecovery()
            } label: {
                if self.isRecovering {
                    ProgressView().controlSize(.small)
                } else {
                    Text(String(localized: "Retry"))
                }
            }
            .disabled(self.isRecovering)
            if isUnavailable {
                Button(String(localized: "Sign Out"), role: .destructive) { self.signOutForRecovery() }
                    .disabled(self.isRecovering)
            }
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var headerView: some View {
        HStack {
            Text(String(localized: "Sign in to YouTube Music"))
                .font(.headline)
            Spacer()
            if self.isCheckingLogin {
                ProgressView()
                    .controlSize(.small)
                    .scaleEffect(0.8)
                    .frame(width: 13, height: 13)
            }
            Button {
                self.dismiss()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(String(localized: "Close"))
        }
        .padding()
    }

    private func runLogin() async {
        guard let attempt = self.authService.loginAttemptID else { return }
        self.lastAttempt = attempt
        if self.authService.isSessionInterrupted {
            await self.accountService.prepareForReauthentication()
        }
        guard !Task.isCancelled, await self.authService.prepareLogin(), !Task.isCancelled else { return }
        self.preparedAttempt = attempt
        while !Task.isCancelled, self.authService.loginAttemptID == attempt {
            await self.completeLogin()
            try? await Task.sleep(for: .seconds(2))
        }
    }

    private func checkLogin() {
        guard !self.isCheckingLogin, self.preparedAttempt != nil, self.preparedAttempt == self.authService.loginAttemptID else { return }
        Task { await self.completeLogin() }
    }

    private func completeLogin() async {
        self.isCheckingLogin = true
        defer { self.isCheckingLogin = false }
        await self.authService.completeLoginIfReady()
    }

    private func retryLoginRecovery() {
        guard !self.isRecovering else { return }
        self.isRecovering = true
        Task {
            defer { self.isRecovering = false }
            await self.authService.retryRecovery()
            if self.authService.isSignedIn {
                self.dismiss()
            } else if self.recovery == nil {
                self.authService.startLogin()
            }
        }
    }

    private func signOutForRecovery() {
        guard !self.isRecovering else { return }
        self.isRecovering = true
        Task {
            defer { self.isRecovering = false }
            if await self.authService.signOut() {
                self.dismiss()
            } else {
                self.signOutFailurePresented = true
            }
        }
    }
}

#Preview {
    let authService = AuthService()
    let client = YTMusicClient(authService: authService)
    LoginSheet()
        .environment(authService)
        .environment(AccountService(ytMusicClient: client, authService: authService))
        .environment(WebKitManager.shared)
}
