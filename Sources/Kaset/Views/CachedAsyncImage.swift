import SwiftUI

struct CachedAsyncImage<Content: View, Placeholder: View>: View {
    private struct Request: Equatable {
        let url: URL?
        let targetSize: CGSize
    }

    let url: URL?
    var targetSize: CGSize = .init(width: 320, height: 320)
    var onFailure: (@MainActor () -> Void)?
    @ViewBuilder let content: (Image) -> Content
    @ViewBuilder let placeholder: () -> Placeholder

    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion
    @State private var loaded: (request: Request, image: NSImage)?

    var body: some View {
        let request = Request(url: self.url, targetSize: self.targetSize)
        let image = self.loaded.flatMap { $0.request == request ? $0.image : nil }
            ?? self.url.flatMap { ImageCache.shared.cachedImage(for: $0, targetSize: self.targetSize) }
        ZStack {
            if let image {
                self.content(Image(nsImage: image)).transition(.opacity)
            } else {
                self.placeholder()
            }
        }
        .animation(self.accessibilityReduceMotion ? nil : .easeIn(duration: 0.25), value: image)
        .task(id: request) {
            guard let url = request.url else { return }
            let image = await ImageCache.shared.image(for: url, targetSize: request.targetSize)
            guard !Task.isCancelled else { return }
            self.loaded = image.map { (request, $0) }
            if image == nil {
                self.onFailure?()
            }
        }
    }
}

struct SizedProgressView: View {
    var body: some View {
        ProgressView()
            .controlSize(.regular)
            .frame(width: 20, height: 20)
    }
}

extension CachedAsyncImage where Placeholder == SizedProgressView {
    init(
        url: URL?,
        targetSize: CGSize = .init(width: 320, height: 320),
        onFailure: (@MainActor () -> Void)? = nil,
        @ViewBuilder content: @escaping (Image) -> Content
    ) {
        self.url = url
        self.targetSize = targetSize
        self.onFailure = onFailure
        self.content = content
        self.placeholder = { SizedProgressView() }
    }
}
