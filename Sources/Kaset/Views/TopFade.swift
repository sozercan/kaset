import SwiftUI

extension EnvironmentValues {
    var themedTopFadeHeight: CGFloat {
        self.deepColorTheme == nil || self.usesProgressiveBlur ? 0 : TopFadeMask.themedHeight
    }
}

enum TopFadeStyle {
    case background, contentMask, themeOnly
}

extension View {
    func topFade(height: CGFloat = 96, style: TopFadeStyle = .background) -> some View {
        self.modifier(TopFade(height: height, style: style))
    }
}

private struct TopFade: ViewModifier {
    let height: CGFloat
    let style: TopFadeStyle

    @Environment(\.usesProgressiveBlur) private var usesProgressiveBlur
    @Environment(\.deepColorTheme) private var theme
    @Environment(\.hasAccentBackground) private var hasAccentBackground

    private var fadesContent: Bool {
        self.hasAccentBackground && self.theme == nil
    }

    func body(content: Content) -> some View {
        if self.usesProgressiveBlur {
            content.modifier(ScrollTopBlur(fadesContent: self.fadesContent, showsGradient: !self.fadesContent))
        } else {
            self.gradient(content)
        }
    }

    @ViewBuilder
    private func gradient(_ content: Content) -> some View {
        switch self.style {
        case .background:
            content.overlay(alignment: .top) {
                LinearGradient(colors: [0.30, 0.18, 0.05, 0].map { Color.black.opacity($0) }, startPoint: .top, endPoint: .bottom)
                    .frame(maxWidth: .infinity)
                    .frame(height: self.height)
                    .ignoresSafeArea(edges: .top)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        case .contentMask:
            content.mask { TopFadeMask(height: self.height) }
        case .themeOnly:
            if self.theme == nil {
                content
            } else {
                content.mask {
                    TopFadeMask(height: self.height)
                        .padding(.horizontal, -ProgressiveBlur.sidebarReach)
                        .ignoresSafeArea(edges: .bottom)
                }
            }
        }
    }
}

struct ScrollTopBlur: ViewModifier {
    private static let rampDistance: CGFloat = 40

    var fadesContent = false
    let showsGradient: Bool

    @Environment(\.usesProgressiveBlur) private var isEnabled
    @State private var strength: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .hidesSystemTopEdgeEffect(self.isEnabled)
            .onScrollGeometryChange(for: CGFloat.self) { [isEnabled] geometry in
                guard isEnabled else { return 0 }
                return min(max((geometry.contentOffset.y + geometry.contentInsets.top) / Self.rampDistance, 0), 1)
            } action: { _, strength in
                self.strength = strength
            }
            .modifier(ContentFade(isEnabled: self.fadesContent, strength: self.strength))
            .overlay(alignment: .top) {
                if self.isEnabled {
                    TopBlur(strength: self.strength, showsGradient: self.showsGradient)
                }
            }
    }
}

private struct ContentFade: ViewModifier {
    let isEnabled: Bool
    let strength: CGFloat

    func body(content: Content) -> some View {
        if self.isEnabled {
            content.mask { ContentReveal(strength: self.strength) }
        } else {
            content
        }
    }
}

private struct ContentReveal: View {
    let strength: CGFloat

    var body: some View {
        GeometryReader { proxy in
            let insets = proxy.safeAreaInsets
            VStack(spacing: 0) {
                LinearGradient(gradient: EdgeFalloff.contentMask(strength: self.strength), startPoint: .top, endPoint: .bottom)
                    .frame(height: insets.top + TopBlur.gradientTail)
                Rectangle()
            }
            .frame(width: proxy.size.width + 2 * ProgressiveBlur.sidebarReach, height: proxy.size.height + insets.top + insets.bottom)
            .offset(x: -ProgressiveBlur.sidebarReach, y: -insets.top)
        }
    }
}

private struct TopBlur: View {
    private static let blurTail: CGFloat = 32
    static let gradientTail: CGFloat = 18

    let strength: CGFloat
    let showsGradient: Bool

    @Environment(\.deepColorTheme) private var theme

    var body: some View {
        GeometryReader { proxy in
            let toolbar = proxy.safeAreaInsets.top
            let color = self.theme?.topEdge.color ?? Color(nsColor: .windowBackgroundColor)
            ZStack(alignment: .top) {
                ProgressiveBlur(edge: .top, strength: self.strength)
                    .frame(height: toolbar + Self.blurTail)
                if self.showsGradient {
                    LinearGradient(gradient: EdgeFalloff.gradient(color), startPoint: .top, endPoint: .bottom)
                        .frame(height: toolbar + Self.gradientTail)
                        .opacity(self.strength)
                }
            }
            .frame(width: proxy.size.width + 2 * ProgressiveBlur.sidebarReach)
            .offset(x: -ProgressiveBlur.sidebarReach, y: -toolbar)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct TopFadeMask: View {
    nonisolated static let themedHeight: CGFloat = 20

    let height: CGFloat

    @Environment(\.deepColorTheme) private var theme

    var body: some View {
        GeometryReader { proxy in
            VStack(spacing: 0) {
                LinearGradient(colors: [.black.opacity(self.theme == nil ? 0.28 : 0), .black], startPoint: .top, endPoint: .bottom)
                    .frame(height: min(self.theme == nil ? self.height : Self.themedHeight, proxy.size.height))
                Rectangle().fill(.black)
                if self.theme != nil {
                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                        .frame(height: Self.themedHeight)
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private extension View {
    @ViewBuilder
    func hidesSystemTopEdgeEffect(_ hidden: Bool) -> some View {
        if #available(macOS 26.0, *) {
            self.scrollEdgeEffectHidden(hidden, for: .top)
        } else {
            self
        }
    }
}
