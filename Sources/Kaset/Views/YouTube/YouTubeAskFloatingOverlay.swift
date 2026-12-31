import SwiftUI

struct YouTubeAskFloatingOverlay: View {
    private static let bottomPadding: CGFloat = 16

    let viewModel: YouTubeAskViewModel
    let playerOffsetMilliseconds: () -> Int64

    var body: some View {
        if self.viewModel.isAvailable, self.viewModel.isExpanded {
            GeometryReader { geometry in
                ZStack {
                    Rectangle()
                        .fill(.clear)
                        .contentShape(Rectangle())
                        .ignoresSafeArea()
                        .accessibilityIdentifier(AccessibilityID.YouTubeContent.askOverlay)
                        .onTapGesture {
                            self.viewModel.setExpanded(false)
                        }

                    self.panel(availableHeight: geometry.size.height)

                    YouTubeAskEscapeKeyMonitor {
                        self.viewModel.setExpanded(false)
                    }
                    .frame(width: 0, height: 0)
                    .accessibilityHidden(true)
                }
            }
            .animation(.easeInOut(duration: 0.15), value: self.viewModel.isExpanded)
        }
    }

    private func panel(availableHeight: CGFloat) -> some View {
        VStack(spacing: 0) {
            YouTubeAskPanelView(
                viewModel: self.viewModel,
                maximumHeight: max(
                    0,
                    availableHeight
                        - MainWindowLayout.aiTaskSurfaceTopPadding
                        - Self.bottomPadding
                ),
                playerOffsetMilliseconds: self.playerOffsetMilliseconds
            )
            .transition(.opacity.combined(with: .scale(scale: 0.95)))

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .padding(.top, MainWindowLayout.aiTaskSurfaceTopPadding)
    }
}
