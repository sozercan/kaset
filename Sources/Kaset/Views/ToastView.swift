import SwiftUI

struct ToastView: View {
    let message: String

    var isError: Bool = false

    var onDismiss: (() -> Void)?

    var body: some View {
        CompatGlassContainer(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: self.isError ? "exclamationmark.triangle.fill" : "info.circle.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(self.isError ? .red : .blue)

                Text(self.message)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(2)

                Spacer(minLength: 0)

                if let dismiss = self.onDismiss {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(String(localized: "Dismiss"))
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(minWidth: 250, maxWidth: 400)
            .compatGlass(in: .rect(cornerRadius: 10))
            .shadow(color: .black.opacity(0.15), radius: 8, y: 4)
        }
        .compatGlassTransition(.materialize)
        .accessibilityIdentifier(AccessibilityID.Toast.container)
    }
}

struct AccountErrorToast: View {
    @Environment(AccountService.self) private var accountService
    @State private var isVisible = false

    var body: some View {
        ZStack {
            if self.isVisible, let error = self.accountService.lastError {
                ToastView(message: self.message(for: error), isError: true, onDismiss: self.dismiss)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.spring(duration: 0.3), value: self.isVisible)
        .task(id: self.accountService.errorSequence) {
            guard self.accountService.lastError != nil else { return }
            self.isVisible = true
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            self.dismiss()
        }
    }

    private func message(for error: Error) -> String {
        if let ytError = error as? YTMusicError {
            return ytError.localizedDescription
        }
        return self.accountService.lastErrorWasFetch
            ? String(localized: "Failed to load accounts. Please try again.")
            : String(localized: "Failed to switch account. Please try again.")
    }

    private func dismiss() {
        self.isVisible = false
        self.accountService.clearError()
    }
}

extension AccessibilityID {
    enum Toast {
        static let container = "toast.container"
    }
}

#Preview("Error Toast") {
    ToastView(message: "Failed to switch account. Please try again.", isError: true)
        .padding()
}

#Preview("Info Toast") {
    ToastView(message: "Account switched successfully", isError: false)
        .padding()
}
