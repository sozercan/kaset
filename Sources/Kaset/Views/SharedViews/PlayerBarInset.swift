import SwiftUI

extension View {
    func playerBarInset(hiddenOn state: LoadingState) -> some View {
        self.playerBarSafeArea {
            switch state {
            case .error: EmptyView()
            default: PlayerBar()
            }
        }
    }

    func playerBarSafeArea(@ViewBuilder _ bar: () -> some View) -> some View {
        self.modifier(PlayerBarSafeArea(bar: bar()))
    }
}

extension EnvironmentValues {
    var usesSystemBottomEdgeEffect: Bool {
        guard #available(macOS 26.0, *) else { return false }
        return self.usesProgressiveBlur && !self.usesLegacyMacOS15UI
    }
}

private struct PlayerBarSafeArea<Bar: View>: ViewModifier {
    let bar: Bar

    @Environment(\.usesSystemBottomEdgeEffect) private var usesSystemBottomEdgeEffect

    func body(content: Content) -> some View {
        let inset = content.safeAreaInset(edge: .bottom, spacing: 0) {
            if !self.usesSystemBottomEdgeEffect { self.bar }
        }
        if #available(macOS 26.0, *) {
            inset
                .safeAreaBar(edge: .bottom, spacing: 0) {
                    if self.usesSystemBottomEdgeEffect { self.bar }
                }
                .scrollEdgeEffectStyle(.soft, for: .bottom)
        } else {
            inset
        }
    }
}
