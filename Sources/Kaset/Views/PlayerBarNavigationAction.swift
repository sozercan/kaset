import SwiftUI

struct PlayerBarNavigationAction: Sendable {
    var openArtist: (@MainActor (Artist) -> Void)?
    var openAlbum: (@MainActor (Playlist) -> Void)?

    static let disabled = PlayerBarNavigationAction()

    @MainActor static func appending(to path: Binding<NavigationPath>) -> PlayerBarNavigationAction {
        PlayerBarNavigationAction(
            openArtist: { path.wrappedValue.append($0) },
            openAlbum: { path.wrappedValue.append($0) }
        )
    }
}

extension EnvironmentValues {
    @Entry var playerBarNavigationAction: PlayerBarNavigationAction = .disabled
    @Entry var playerBarCurrentAlbumIDs: Set<String> = []
    @Entry var playerBarCurrentArtistID: String?
}

enum PlayerBarCurrentRoute {
    static func albumIDs(for playlist: Playlist, detail: PlaylistDetail?) -> Set<String> {
        guard playlist.isAlbum else { return [] }
        let trackAlbumIDs = detail?.tracks.compactMap(\.album).filter(\.hasNavigableId).map(\.id) ?? []
        return Set([playlist.id, playlist.libraryTargetId, detail?.libraryTargetId].compactMap(\.self) + trackAlbumIDs)
    }

    static func isAlbum(_ album: Playlist, in routeAlbumIDs: Set<String>) -> Bool {
        !routeAlbumIDs.isDisjoint(with: [album.id, album.libraryTargetId].compactMap(\.self))
    }

    static func isArtist(_ artist: Artist, routeArtistID: String?) -> Bool {
        guard let routeArtistID else { return false }
        return artist.id == routeArtistID || artist.publicChannelId == routeArtistID
    }
}

private struct VisibleMusicPage: ViewModifier {
    let destination: MusicNavigationDestination
    let albumIDs: Set<String>
    @Environment(MusicNavigationRequests.self) private var requests: MusicNavigationRequests?
    @State private var page: MusicNavigationRequest?

    func body(content: Content) -> some View {
        content
            .onAppear { self.register() }
            .onChange(of: self.destination) { if self.page != nil { self.register() } }
            .onChange(of: self.albumIDs) { if self.page != nil { self.register() } }
            .onDisappear {
                if let page { self.requests?.disappeared(page) }
                self.page = nil
            }
    }

    private func register() {
        let page = MusicNavigationRequest(destination: self.destination, albumIDs: self.albumIDs)
        self.page = page
        self.requests?.appeared(page)
    }
}

private struct PlayerBarMusicNavigationModifier: ViewModifier {
    @Binding var navigationPath: NavigationPath
    @Environment(MusicNavigationRequests.self) private var musicNavigation: MusicNavigationRequests?

    func body(content: Content) -> some View {
        let pending = self.musicNavigation?.pending
        content
            .environment(\.playerBarNavigationAction, .appending(to: self.$navigationPath))
            .background {
                Color.clear
                    .onAppear { self.open(pending) }
                    .id(pending?.id)
            }
    }

    private func open(_ request: MusicNavigationRequest?) {
        guard let request, self.musicNavigation?.consume(request) == true else { return }
        switch request.destination {
        case let .artist(artist): self.push(artist)
        case let .album(album): self.push(album)
        }
    }

    private func push(_ destination: some Hashable) {
        if !self.navigationPath.isEmpty {
            var next = self.navigationPath
            next.removeLast()
            next.append(destination)
            guard next != self.navigationPath else { return }
        }
        self.navigationPath.append(destination)
    }
}

extension View {
    func visibleMusicPage(_ destination: MusicNavigationDestination, albumIDs: Set<String> = []) -> some View {
        self.modifier(VisibleMusicPage(destination: destination, albumIDs: albumIDs))
    }

    func playerBarMusicNavigation(path: Binding<NavigationPath>) -> some View {
        self.modifier(PlayerBarMusicNavigationModifier(navigationPath: path))
    }
}

private struct SidebarReselectNavigationModifier: ViewModifier {
    @Binding var navigationPath: NavigationPath
    let navigationItem: NavigationItem
    @Environment(\.sidebarNavigationReselectGenerations) private var reselectGenerations

    func body(content: Content) -> some View {
        content.onChange(of: self.reselectGenerations.wrappedValue[self.navigationItem, default: 0]) { _, _ in
            guard !self.navigationPath.isEmpty else { return }
            self.navigationPath = NavigationPath()
        }
    }
}

extension View {
    func popsNavigationStackOnSidebarReselect(
        path: Binding<NavigationPath>,
        for navigationItem: NavigationItem
    ) -> some View {
        self.modifier(SidebarReselectNavigationModifier(
            navigationPath: path,
            navigationItem: navigationItem
        ))
    }
}
