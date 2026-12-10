import SwiftUI

@MainActor private var staggeredIndicesShown: Set<Int> = []

private struct StaggeredAppearanceModifier: ViewModifier {
    let index: Int
    @State private var isVisible = false

    func body(content: Content) -> some View {
        content
            .opacity(self.isVisible ? 1 : 0)
            .offset(y: self.isVisible ? 0 : 20)
            .onAppear {
                guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
                      staggeredIndicesShown.insert(self.index).inserted
                else {
                    self.isVisible = true
                    return
                }
                withAnimation(AppAnimation.smooth.delay(AppAnimation.stagger(for: self.index))) {
                    self.isVisible = true
                }
            }
    }
}

private struct FadeInModifier: ViewModifier {
    let delay: Double
    @State private var opacity: Double = 0

    func body(content: Content) -> some View {
        content
            .opacity(self.opacity)
            .onAppear {
                guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
                    self.opacity = 1
                    return
                }
                withAnimation(.easeIn(duration: 0.3).delay(self.delay)) {
                    self.opacity = 1
                }
            }
    }
}

extension View {
    func staggeredAppearance(index: Int) -> some View {
        self.modifier(StaggeredAppearanceModifier(index: index))
    }

    func fadeIn(delay: Double = 0) -> some View {
        self.modifier(FadeInModifier(delay: delay))
    }
}
