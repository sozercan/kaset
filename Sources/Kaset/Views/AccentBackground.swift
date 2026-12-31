import SwiftUI

private struct AccentBackground: View {
    let imageURL: URL?
    @Environment(\.colorScheme) private var colorScheme
    @State private var palette: ColorExtractor.ColorPalette = .default
    @State private var isLoaded = false

    var body: some View {
        ZStack {
            if self.colorScheme == .dark {
                LinearGradient(
                    colors: [self.palette.primary, self.palette.secondary, Color(nsColor: .windowBackgroundColor).opacity(0.95)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                RadialGradient(colors: [self.palette.primary.opacity(0.3), .clear], center: .topLeading, startRadius: 0, endRadius: 500)
            } else {
                Color(nsColor: .windowBackgroundColor)
                LinearGradient(colors: [0.4, 0.15, 0].map { self.palette.lightTint.opacity($0) }, startPoint: .top, endPoint: .center)
            }
        }
        .animation(.easeInOut(duration: 0.5), value: self.isLoaded)
        .animation(.easeInOut(duration: 0.3), value: self.colorScheme)
        .task(id: self.imageURL) {
            let palette = if let imageURL {
                await ColorExtractor.cachedPalette(for: imageURL)
            } else {
                ColorExtractor.ColorPalette.default
            }
            guard !Task.isCancelled else { return }
            self.palette = palette
            self.isLoaded = true
        }
    }
}

extension EnvironmentValues {
    @Entry var hasAccentBackground = false
}

extension View {
    func accentBackground(from imageURL: URL?, preview: URL? = nil) -> some View {
        self
            .environment(\.hasAccentBackground, true)
            .background {
                if !SettingsManager.shared.deepColorMatchEnabled {
                    AccentBackground(imageURL: imageURL).ignoresSafeArea()
                }
            }
            .deepColorPage(artwork: [imageURL, preview])
    }
}
