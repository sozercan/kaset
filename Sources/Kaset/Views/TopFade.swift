import SwiftUI

enum TopFadeStyle {
    case background, contentMask
}

extension View {
    @ViewBuilder
    func topFade(height: CGFloat = 96, style: TopFadeStyle = .background) -> some View {
        switch style {
        case .background:
            self.overlay(alignment: .top) {
                LinearGradient(colors: [0.30, 0.18, 0.05, 0].map { Color.black.opacity($0) }, startPoint: .top, endPoint: .bottom)
                    .frame(maxWidth: .infinity)
                    .frame(height: height)
                    .ignoresSafeArea(edges: .top)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        case .contentMask:
            self.mask {
                GeometryReader { proxy in
                    VStack(spacing: 0) {
                        LinearGradient(colors: [.black.opacity(0.28), .black], startPoint: .top, endPoint: .bottom)
                            .frame(height: min(height, proxy.size.height))
                        Rectangle().fill(.black)
                    }
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
        }
    }
}
