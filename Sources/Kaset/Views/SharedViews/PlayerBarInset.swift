import SwiftUI

extension View {
    func playerBarInset(hiddenOn state: LoadingState) -> some View {
        self.safeAreaInset(edge: .bottom, spacing: 0) {
            switch state {
            case .error: EmptyView()
            default: PlayerBar()
            }
        }
    }
}
