import SwiftUI

struct PlayerBarNavigationAction: Sendable {
    var open: (@MainActor (MusicDestination) -> Void)?

    static let disabled = PlayerBarNavigationAction()

    @MainActor static func appending(to path: Binding<NavigationPath>) -> PlayerBarNavigationAction {
        PlayerBarNavigationAction { path.wrappedValue.append($0) }
    }
}

extension EnvironmentValues {
    @Entry var playerBarNavigationAction: PlayerBarNavigationAction = .disabled
    @Entry var playerBarCurrentAlbumIDs: Set<String> = []
    @Entry var playerBarCurrentArtistID: String?
}

enum PlayerBarCurrentRoute {
    static func albumIDs(for collection: TrackCollection, detail: TrackCollectionDetail?) -> Set<String> {
        guard let album = collection.album else { return [] }
        let trackAlbumIDs = detail?.tracks.compactMap(\.album).filter(\.hasNavigableId).map(\.id) ?? []
        return [album, detail?.collection.album].compactMap(\.self)
            .reduce(into: Set(trackAlbumIDs)) { $0.formUnion(LibraryContentIdentity.albumKeys(for: $1)) }
    }

    static func isAlbum(_ album: Album, in routeAlbumIDs: Set<String>) -> Bool {
        !routeAlbumIDs.isDisjoint(with: LibraryContentIdentity.albumKeys(for: album))
    }

    static func isArtist(_ artist: Artist, routeArtistID: String?) -> Bool {
        guard let routeArtistID else { return false }
        return artist.id == routeArtistID || artist.publicChannelId == routeArtistID
    }
}

private struct PlayerBarMusicNavigationModifier: ViewModifier {
    @Binding var navigationPath: NavigationPath

    func body(content: Content) -> some View {
        content
            .environment(\.playerBarNavigationAction, .appending(to: self.$navigationPath))
    }
}

extension View {
    func playerBarMusicNavigation(path: Binding<NavigationPath>) -> some View {
        self.modifier(PlayerBarMusicNavigationModifier(navigationPath: path))
    }
}

extension View {
    func musicDestinations(client: any YTMusicClientProtocol) -> some View {
        self.swipeBackNavigationDestination(for: MusicDestination.self) { MusicDestinationView(destination: $0, client: client) }
    }
}
