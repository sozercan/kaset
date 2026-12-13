import SwiftUI

struct PlayerBarArtworkView<Content: View>: View {
    let width: CGFloat
    let height: CGFloat
    let cornerRadius: CGFloat
    var showsHoverOverlay = true
    var isLoading = false
    @ViewBuilder var content: () -> Content

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var isHovering = false

    var body: some View {
        let isDark = self.colorScheme == .dark
        let showsOverlay = self.showsHoverOverlay && (self.isHovering || self.isLoading)
        ZStack {
            if !self.reduceTransparency {
                self.content()
                    .frame(width: self.width, height: self.height)
                    .clipShape(.rect(cornerRadius: self.cornerRadius, style: .continuous))
                    .compositingGroup()
                    .saturation(isDark ? 1.85 : 2.05)
                    .brightness(isDark ? 0 : 0.04)
                    .scaleEffect(self.width > self.height ? 1.16 : 1.22)
                    .blur(radius: min(max(self.width, self.height) * 0.18, 7))
                    .blendMode(isDark ? .plusLighter : .multiply)
                    .opacity(isDark ? 0.40 : 0.50)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }

            ZStack {
                self.content()
                    .frame(width: self.width, height: self.height)
                    .blur(radius: showsOverlay ? 3 : 0)

                if showsOverlay {
                    RoundedRectangle(cornerRadius: self.cornerRadius, style: .continuous)
                        .fill(.white.opacity(isDark ? 0.14 : 0.42))
                    if self.isLoading {
                        ProgressView().controlSize(.small).scaleEffect(0.55)
                    } else {
                        Image(systemName: "music.pages.fill")
                            .font(.system(size: min(self.width, self.height) >= 32 ? 14 : 13, weight: .semibold))
                    }
                }
            }
            .clipShape(.rect(cornerRadius: self.cornerRadius, style: .continuous))
        }
        .frame(width: self.width, height: self.height)
        .contentShape(.rect(cornerRadius: self.cornerRadius, style: .continuous))
        .animation(.easeInOut(duration: 0.16), value: showsOverlay)
        .onHover { self.isHovering = $0 }
    }
}
