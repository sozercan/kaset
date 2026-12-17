import SwiftUI

@MainActor
@Observable
final class DeepColorService {
    static let music = DeepColorService()
    static let video = DeepColorService()

    private struct Page {
        let id: UUID
        var palette: ArtworkPalette?
    }

    private static let knownLimit = 256
    static let transition = Animation.easeOut(duration: 0.35)

    private(set) var trackPalette: ArtworkPalette?
    private(set) var pagePalette: ArtworkPalette?

    @ObservationIgnored private var pages: [Page] = []
    @ObservationIgnored private var handoff: Task<Void, Never>?
    @ObservationIgnored private let handoffDelay: Duration
    @ObservationIgnored private var known: [URL: ArtworkPalette] = [:]
    @ObservationIgnored private let loadPalette: @Sendable (URL) async -> ArtworkPalette?

    init(
        handoffDelay: Duration = .milliseconds(80),
        loadPalette: @escaping @Sendable (URL) async -> ArtworkPalette? = { await ArtworkPalette.load($0) }
    ) {
        self.handoffDelay = handoffDelay
        self.loadPalette = loadPalette
    }

    func followTrack(artwork: [URL]) async {
        let palette = await self.firstPalette(for: artwork)
        guard !Task.isCancelled else { return }
        self.setTrackPalette(palette)
    }

    func preload(artwork: [URL]) async {
        _ = await self.firstPalette(for: artwork)
    }

    func openPage(_ id: UUID, showing artwork: [URL] = []) {
        guard !self.pages.contains(where: { $0.id == id }) else { return }
        self.pages.append(Page(id: id, palette: artwork.lazy.compactMap { self.known[$0] }.first))
        self.refreshPage()
    }

    func openPage(_ id: UUID, artwork: [URL]) async {
        self.openPage(id)
        let palette = await self.firstPalette(for: artwork)
        guard !Task.isCancelled, let index = self.pages.firstIndex(where: { $0.id == id }) else { return }
        if let palette {
            self.pages[index].palette = palette
        } else if self.pages[index].palette == nil {
            self.pages.remove(at: index)
        }
        self.refreshPage()
    }

    func closePage(_ id: UUID) {
        self.pages.removeAll { $0.id == id }
        self.handoff?.cancel()
        self.handoff = Task {
            try? await Task.sleep(for: self.handoffDelay)
            guard !Task.isCancelled else { return }
            self.refreshPage()
        }
    }

    func finishHandoff() async {
        await self.handoff?.value
    }

    private func firstPalette(for artwork: [URL]) async -> ArtworkPalette? {
        for url in artwork {
            if let palette = await self.palette(for: url) {
                return palette
            }
            guard !Task.isCancelled else { return nil }
        }
        return nil
    }

    private func palette(for url: URL) async -> ArtworkPalette? {
        if let palette = self.known[url] {
            return palette
        }
        guard let palette = await self.loadPalette(url) else { return nil }
        if self.known.count >= Self.knownLimit {
            self.known.removeAll()
        }
        self.known[url] = palette
        return palette
    }

    private func refreshPage() {
        guard let current = self.pages.last else {
            self.setPagePalette(nil)
            return
        }
        if let palette = current.palette {
            self.setPagePalette(palette)
        }
    }

    private func setTrackPalette(_ palette: ArtworkPalette?) {
        guard palette != self.trackPalette else { return }
        withAnimation(Self.transition) { self.trackPalette = palette }
    }

    private func setPagePalette(_ palette: ArtworkPalette?) {
        guard palette != self.pagePalette else { return }
        withAnimation(Self.transition) { self.pagePalette = palette }
    }
}
