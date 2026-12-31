import AppKit
import SwiftUI
import Testing
@testable import Kaset

@MainActor
@Suite(.serialized, .tags(.model))
struct PlayerBarNavigationTests {
    private static let artist = Artist(id: "UC_TEST_ARTIST", name: "Test Artist")
    private static let albumID = "MPREb_TEST_ALBUM"
    private static let albumPlaylistID = "OLAK5uy_TEST_ALBUM"

    private static func playlist(id: String, libraryTargetId: String? = nil) -> Playlist {
        Playlist(id: id, title: "Test Album", description: nil, thumbnailURL: nil, trackCount: nil, libraryTargetId: libraryTargetId)
    }

    @Test("Navigation applied to a NavigationStack reaches its root and pushed pages")
    func stackNavigationReachesPushedPages() throws {
        let store = PathStore()
        store.path.append("pushed")
        let probe = ActionProbe()

        let window = Self.host(
            NavigationStack(path: store.binding) {
                ActionReader(label: "root", probe: probe)
                    .navigationDestination(for: String.self) { ActionReader(label: $0, probe: probe) }
            }
            .playerBarMusicNavigation(path: store.binding)
        ) { probe.actions["root"] != nil && probe.actions["pushed"] != nil }
        defer { window.close() }

        let rootAction = try #require(probe.actions["root"])
        let pushedAction = try #require(probe.actions["pushed"])
        rootAction.openAlbum?(Self.playlist(id: Self.albumID))
        pushedAction.openArtist?(Self.artist)
        #expect(store.path.count == 3)
    }

    @Test("Pages pushed in a split view detail stack keep the player bar navigation")
    func splitViewPushedPagesKeepNavigation() throws {
        let store = PathStore()
        let probe = ActionProbe()
        let window = Self.host(
            NavigationSplitView {
                Text("sidebar")
            } detail: {
                NavigationStack(path: store.binding) {
                    ActionReader(label: "root", probe: probe)
                        .swipeBackNavigationDestination(for: String.self) { ActionReader(label: $0, probe: probe) }
                        .playerBarMusicNavigation(path: store.binding)
                }
                .playerBarMusicNavigation(path: store.binding)
            }
        ) { probe.actions["root"] != nil }
        defer { window.close() }

        store.path.append("pushed")
        Self.spin { probe.actions["pushed"] != nil }

        let pushedAction = try #require(probe.actions["pushed"])
        pushedAction.openArtist?(Self.artist)
        #expect(store.path.count == 2)
    }

    @Test("A link request pushes its page once, even when several modifiers share the path")
    func linkRequestPushesOnce() {
        let store = PathStore()
        var presentedAlbum: String?
        let requests = MusicNavigationRequests()
        requests.request(.artist(Self.artist))

        let window = Self.host(
            NavigationStack(path: store.binding) {
                Text("root")
                    .navigationDestination(for: Artist.self) { Text($0.name) }
                    .navigationDestination(for: Playlist.self) { album in
                        Text(album.title).onAppear { presentedAlbum = album.id }
                    }
                    .playerBarMusicNavigation(path: store.binding)
            }
            .playerBarMusicNavigation(path: store.binding)
            .environment(requests)
        ) { requests.pending == nil }
        defer { window.close() }

        #expect(store.path.count == 1)
        requests.request(.album(Self.playlist(id: Self.albumID)))
        Self.spin { presentedAlbum == Self.albumID }
        #expect(presentedAlbum == Self.albumID)
        #expect(store.path.count == 2)
        requests.request(.album(Self.playlist(id: Self.albumID)))
        Self.spin { requests.pending == nil }
        #expect(requests.pending == nil)
        #expect(store.path.count == 2)
    }

    @Test("A visible album consumes its own link even if metadata differs, but can be reopened after Back")
    func visibleAlbumLink() {
        let requests = MusicNavigationRequests()
        let route = Self.playlist(id: Self.albumID)
        let detail = PlaylistDetail(playlist: route, tracks: [], libraryTargetId: Self.albumPlaylistID)
        let album = MusicNavigationRequest(destination: .album(route), albumIDs: PlayerBarCurrentRoute.albumIDs(for: route, detail: detail))
        requests.appeared(album)
        requests.request(.album(Self.playlist(id: Self.albumPlaylistID)))
        #expect(requests.pending == nil)
        requests.disappeared(album)
        requests.request(.album(Self.playlist(id: Self.albumID)))
        #expect(requests.pending != nil)
    }

    @Test("Only album pages report album IDs, including the library alias and the album its tracks name")
    func albumIDsIncludeAliases() {
        let route = Self.playlist(id: Self.albumID)
        let aliasDetail = PlaylistDetail(playlist: route, tracks: [], libraryTargetId: Self.albumPlaylistID)
        #expect(PlayerBarCurrentRoute.albumIDs(for: route, detail: nil) == [Self.albumID])
        #expect(PlayerBarCurrentRoute.albumIDs(for: route, detail: aliasDetail) == [Self.albumID, Self.albumPlaylistID])
        #expect(PlayerBarCurrentRoute.albumIDs(for: Self.playlist(id: "PL_TEST"), detail: nil).isEmpty)

        let olakRoute = Self.playlist(id: Self.albumPlaylistID)
        let album = Album(id: Self.albumID, title: "Test Album", artists: [], thumbnailURL: nil, year: nil, trackCount: nil)
        let unnamedAlbum = Album(id: UUID().uuidString, title: "Test Album", artists: [], thumbnailURL: nil, year: nil, trackCount: nil)
        let tracks = [album, unnamedAlbum].enumerated().map { index, album in
            Song(id: "track-\(index)", title: "Track", artists: [Self.artist], album: album, videoId: "video-\(index)")
        }
        let trackDetail = PlaylistDetail(playlist: olakRoute, tracks: tracks, libraryTargetId: Self.albumPlaylistID)
        #expect(PlayerBarCurrentRoute.albumIDs(for: olakRoute, detail: trackDetail) == [Self.albumPlaylistID, Self.albumID])
    }

    @Test("Album and artist targets match the current page through any of their IDs")
    func routeMatching() {
        let routeIDs: Set = [Self.albumID, Self.albumPlaylistID]
        #expect(PlayerBarCurrentRoute.isAlbum(Self.playlist(id: Self.albumID), in: routeIDs))
        #expect(PlayerBarCurrentRoute.isAlbum(Self.playlist(id: Self.albumPlaylistID), in: routeIDs))
        #expect(PlayerBarCurrentRoute.isAlbum(Self.playlist(id: Self.albumID, libraryTargetId: Self.albumPlaylistID), in: [Self.albumPlaylistID]))
        #expect(!PlayerBarCurrentRoute.isAlbum(Self.playlist(id: "MPREb_OTHER_ALBUM"), in: routeIDs))
        #expect(!PlayerBarCurrentRoute.isAlbum(Self.playlist(id: Self.albumID), in: []))

        let libraryArtist = Artist(id: "MPLA\(Self.artist.id)", name: Self.artist.name)
        #expect(PlayerBarCurrentRoute.isArtist(Self.artist, routeArtistID: Self.artist.id))
        #expect(PlayerBarCurrentRoute.isArtist(libraryArtist, routeArtistID: Self.artist.id))
        #expect(!PlayerBarCurrentRoute.isArtist(Self.artist, routeArtistID: "UC_OTHER_ARTIST"))
        #expect(!PlayerBarCurrentRoute.isArtist(Self.artist, routeArtistID: nil))
    }

    private static func host(_ view: some View, until isReady: () -> Bool) -> NSWindow {
        _ = NSApplication.shared
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 300), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: view)
        window.orderFrontRegardless()

        Self.spin(until: isReady)
        return window
    }

    private static func spin(until isReady: () -> Bool) {
        let deadline = Date().addingTimeInterval(30)
        while !isReady(), Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
    }
}

@MainActor
@Observable
private final class PathStore {
    var path = NavigationPath()

    var binding: Binding<NavigationPath> {
        Binding(get: { self.path }, set: { self.path = $0 })
    }
}

@MainActor
private final class ActionProbe {
    var actions: [String: PlayerBarNavigationAction] = [:]
}

private struct ActionReader: View {
    let label: String
    let probe: ActionProbe
    @Environment(\.playerBarNavigationAction) private var action

    var body: some View {
        Text(self.label)
            .onAppear { self.probe.actions[self.label] = self.action }
    }
}
