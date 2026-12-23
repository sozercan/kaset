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

    private static func album(id: String, libraryTargetId: String? = nil) -> Album {
        Album(id: id, title: "Test Album", artists: [], thumbnailURL: nil, year: nil, trackCount: nil, libraryTargetId: libraryTargetId)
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
        rootAction.open?(.album(Self.album(id: Self.albumID)))
        pushedAction.open?(.artist(Self.artist))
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
        pushedAction.open?(.artist(Self.artist))
        #expect(store.path.count == 2)
    }

    @Test("Only album pages report album IDs, including the library alias and the album its tracks name")
    func albumIDsIncludeAliases() {
        let route = TrackCollection.album(Self.album(id: Self.albumID))
        let aliasDetail = TrackCollectionDetail(album: Self.album(id: Self.albumID, libraryTargetId: Self.albumPlaylistID), tracks: [])
        #expect(PlayerBarCurrentRoute.albumIDs(for: route, detail: nil) == [Self.albumID])
        #expect(PlayerBarCurrentRoute.albumIDs(for: route, detail: aliasDetail) == [Self.albumID, Self.albumPlaylistID])
        #expect(PlayerBarCurrentRoute.albumIDs(for: .playlist(TestFixtures.makePlaylist(id: "PL_TEST")), detail: nil).isEmpty)

        let olakRoute = TrackCollection.album(Self.album(id: Self.albumPlaylistID))
        let album = Album(id: Self.albumID, title: "Test Album", artists: [], thumbnailURL: nil, year: nil, trackCount: nil)
        let unnamedAlbum = Album(id: UUID().uuidString, title: "Test Album", artists: [], thumbnailURL: nil, year: nil, trackCount: nil)
        let tracks = [album, unnamedAlbum].enumerated().map { index, album in
            Song(id: "track-\(index)", title: "Track", artists: [Self.artist], album: album, videoId: "video-\(index)")
        }
        let trackDetail = TrackCollectionDetail(album: Self.album(id: Self.albumPlaylistID, libraryTargetId: Self.albumPlaylistID), tracks: tracks)
        #expect(PlayerBarCurrentRoute.albumIDs(for: olakRoute, detail: trackDetail) == [Self.albumPlaylistID, Self.albumID])
    }

    @Test("Album and artist targets match the current page through any of their IDs")
    func routeMatching() {
        let routeIDs: Set = [Self.albumID, Self.albumPlaylistID]
        #expect(PlayerBarCurrentRoute.isAlbum(Self.album(id: Self.albumID), in: routeIDs))
        #expect(PlayerBarCurrentRoute.isAlbum(Self.album(id: Self.albumPlaylistID), in: routeIDs))
        #expect(PlayerBarCurrentRoute.isAlbum(Self.album(id: Self.albumID, libraryTargetId: Self.albumPlaylistID), in: [Self.albumPlaylistID]))
        #expect(!PlayerBarCurrentRoute.isAlbum(Self.album(id: "MPREb_OTHER_ALBUM"), in: routeIDs))
        #expect(!PlayerBarCurrentRoute.isAlbum(Self.album(id: Self.albumID), in: []))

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
