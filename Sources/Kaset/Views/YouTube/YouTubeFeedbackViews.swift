import SwiftUI

struct YouTubeFeedbackContextMenu: ViewModifier {
    @Environment(AuthService.self) private var authService

    let video: YouTubeVideo
    let send: (YouTubeFeedbackAction) -> Void

    func body(content: Content) -> some View {
        if self.video.feedbackActions.isEmpty || !self.authService.hasPersonalAccount {
            content
        } else {
            content.contextMenu {
                ForEach(self.video.feedbackActions, id: \.kind) { action in
                    Button {
                        self.send(action)
                    } label: {
                        Label(action.title, systemImage: action.systemImage)
                    }
                }
            }
        }
    }
}

extension View {
    func youtubeFeedbackContextMenu(
        for video: YouTubeVideo,
        send: @escaping (YouTubeFeedbackAction) -> Void
    ) -> some View {
        self.modifier(YouTubeFeedbackContextMenu(video: video, send: send))
    }
}

struct YouTubeFeedbackToastOverlay: View {
    let viewModel: YouTubeHomeViewModel

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showsFailure = false

    private static let confirmationDuration: Duration = .seconds(10)
    private static let failureDuration: Duration = .seconds(4)

    var body: some View {
        VStack(spacing: 8) {
            if let dismissal = self.viewModel.lastDismissal {
                YouTubeFeedbackToast(dismissal: dismissal) {
                    Task {
                        await self.viewModel.undoLastDismissal(id: dismissal.id)
                    }
                } dismiss: {
                    self.viewModel.clearLastDismissal(id: dismissal.id)
                }
                .task(id: self.viewModel.isUndoingDismissal ? nil : dismissal.id) {
                    guard !self.viewModel.isUndoingDismissal else { return }
                    try? await Task.sleep(for: Self.confirmationDuration)
                    guard !Task.isCancelled else { return }
                    self.viewModel.clearLastDismissal(id: dismissal.id)
                }
                .transition(.move(edge: .top).combined(with: .opacity))
            }

            if self.showsFailure {
                ToastView(
                    message: String(localized: "Couldn't send feedback to YouTube."),
                    isError: true
                ) {
                    self.showsFailure = false
                }
                .task(id: self.viewModel.feedbackFailure) {
                    try? await Task.sleep(for: Self.failureDuration)
                    guard !Task.isCancelled else { return }
                    self.showsFailure = false
                }
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .padding(.top, 12)
        .animation(self.reduceMotion ? nil : .spring(duration: 0.3), value: self.viewModel.lastDismissal?.id)
        .animation(self.reduceMotion ? nil : .spring(duration: 0.3), value: self.showsFailure)
        .onChange(of: self.viewModel.feedbackFailure) { _, _ in
            self.showsFailure = true
        }
    }
}

private struct YouTubeFeedbackToast: View {
    let dismissal: YouTubeFeedbackDismissal
    let undo: () -> Void
    let dismiss: () -> Void

    var body: some View {
        CompatGlassContainer(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: self.dismissal.action.systemImage)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)

                Text(self.dismissal.action.confirmationText ?? self.dismissal.action.title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(2)

                Spacer(minLength: 0)

                if self.dismissal.canUndo {
                    Button(self.dismissal.action.undoTitle ?? String(localized: "Undo"), action: self.undo)
                        .buttonStyle(.borderless)
                        .fontWeight(.semibold)
                        .accessibilityIdentifier(AccessibilityID.YouTubeContent.feedbackUndoButton)
                }

                Button(action: self.dismiss) {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(String(localized: "Dismiss"))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(minWidth: 250, maxWidth: 420)
            .compatGlass(in: .rect(cornerRadius: 10))
            .shadow(color: .black.opacity(0.15), radius: 8, y: 4)
        }
        .compatGlassTransition(.materialize)
        .accessibilityIdentifier(AccessibilityID.YouTubeContent.feedbackToast)
    }
}

extension AccessibilityID.YouTubeContent {
    static let feedbackToast = "youtubeContent.feedbackToast"
    static let feedbackUndoButton = "youtubeContent.feedbackUndoButton"
}
