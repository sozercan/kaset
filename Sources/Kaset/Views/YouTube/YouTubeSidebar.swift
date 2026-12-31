import SwiftUI

struct YouTubeSidebar: View {
    @Binding var selection: YouTubeNavigationItem?
    var onReselect: ((YouTubeNavigationItem) -> Void)?
    @Environment(AuthService.self) private var authService
    @State private var settings = SettingsManager.shared

    var body: some View {
        List {
            SidebarProfileView()
            self.row(for: .search)
            self.row(for: .home)
            if self.hasPersonalAccount {
                self.row(for: .subscriptions)
            }

            CollapsibleSidebarSection(section: .videoDiscover) {
                self.row(for: .explore)
                if !self.settings.hideYouTubeShorts {
                    self.row(for: .shorts)
                }
            }

            if self.hasPersonalAccount {
                CollapsibleSidebarSection(section: .videoCollection) {
                    self.row(for: .likedVideos)
                    self.row(for: .watchLater)
                    self.row(for: .playlists)
                    self.row(for: .history)
                }
            }
        }
        .listStyle(.sidebar)
        .accessibilityIdentifier(AccessibilityID.YouTubeSidebar.container)
        .sidebarSurface()
        .onChange(of: self.settings.hideYouTubeShorts, initial: true) { _, hidden in
            if hidden, self.selection == .shorts {
                self.selection = .home
            }
        }
    }

    private var hasPersonalAccount: Bool {
        self.authService.hasPersonalAccount
    }

    private func row(for item: YouTubeNavigationItem) -> some View {
        KasetSidebarRow(
            title: item.displayName,
            systemImage: item.icon,
            isSelected: self.selection == item
        ) {
            self.select(item)
        }
        .accessibilityIdentifier(AccessibilityID.YouTubeSidebar.item(for: item))
    }

    private func select(_ item: YouTubeNavigationItem) {
        if self.selection == item {
            self.onReselect?(item)
            HapticService.navigation()
            return
        }
        self.selection = item
        HapticService.navigation()
    }
}

extension AccessibilityID {
    enum YouTubeSidebar {
        static let container = "youtubeSidebar"

        static func item(for item: YouTubeNavigationItem) -> String {
            "youtubeSidebar.\(item.rawValue)"
        }
    }
}

#Preview {
    YouTubeSidebar(selection: .constant(.home))
        .frame(width: 220)
        .environment(AuthService())
}
