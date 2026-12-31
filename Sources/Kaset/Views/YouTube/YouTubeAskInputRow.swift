import SwiftUI

struct YouTubeAskInputRow: View {
    let viewModel: YouTubeAskViewModel
    let playerOffsetMilliseconds: () -> Int64
    var focusedControl: FocusState<YouTubeAskPanelView.FocusTarget?>.Binding

    var body: some View {
        @Bindable var viewModel = self.viewModel

        HStack(spacing: 12) {
            Image(systemName: "sparkles")
                .font(.system(size: 16))
                .foregroundStyle(.tint)
                .accessibilityHidden(true)

            TextField(String(localized: "Ask anything about this video..."), text: $viewModel.inputText)
                .textFieldStyle(.plain)
                .font(.system(size: 16))
                .focused(self.focusedControl, equals: .input)
                .onSubmit {
                    guard self.viewModel.canSubmitInput else { return }
                    self.viewModel.submitInput(
                        playerOffsetMilliseconds: self.playerOffsetMilliseconds()
                    )
                }
                .disabled(!self.viewModel.acceptsFreeTextInput)
                .accessibilityIdentifier(AccessibilityID.YouTubeContent.askInput)

            self.inputAccessory

            Divider()
                .frame(height: 18)
                .opacity(0.3)

            self.closeButton
        }
    }

    @ViewBuilder
    private var inputAccessory: some View {
        if self.viewModel.isBusy {
            ProgressView()
                .controlSize(.small)
                .scaleEffect(0.7)
                .frame(width: 11, height: 11)
        } else if !self.viewModel.inputText.isEmpty {
            Button {
                self.viewModel.inputText = ""
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help(String(localized: "Clear input"))
            .accessibilityLabel(String(localized: "Clear input"))
        }
    }

    private var closeButton: some View {
        Button {
            self.viewModel.setExpanded(false)
        } label: {
            Image(systemName: "xmark")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
        }
        .buttonStyle(.plain)
        .focused(self.focusedControl, equals: .close)
        .help(String(localized: "Collapse Ask Gemini"))
        .accessibilityLabel(String(localized: "Collapse Ask Gemini"))
        .accessibilityIdentifier(AccessibilityID.YouTubeContent.askToggle)
    }
}
