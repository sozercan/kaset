import SwiftUI

enum MusicRoute: Hashable {
    case item(NavigationItem)
    case pinned(SidebarPinnedItem)

    @MainActor
    func available(in pins: SidebarPinnedItemsManager) -> MusicRoute {
        if case let .pinned(item) = self, !pins.isPinned(item) {
            .item(.home)
        } else {
            self
        }
    }
}

enum MainWindowSheet: Identifiable {
    case login
    case whatsNew(WhatsNew, requested: WhatsNew.Version)

    var id: String {
        switch self {
        case .login: "login"
        case let .whatsNew(whatsNew, requested): "\(requested)::\(whatsNew.version)"
        }
    }
}

@MainActor
@Observable
final class MainWindowModel {
    @ObservationIgnored let services: AppServices
    private(set) var pages: MusicPages
    private(set) var youtube: YouTubeViewModelStore
    var musicRoute: MusicRoute? {
        didSet {
            if oldValue != self.musicRoute {
                self.musicPath = NavigationPath()
                if case let .item(item) = self.musicRoute {
                    SettingsManager.shared.lastUsedPage = item
                }
            }
        }
    }

    var videoRoute: YouTubeNavigationItem? = .home
    var sheet: MainWindowSheet?
    var isCommandBarPresented = false
    var searchFocusTrigger = false
    var likedMusicPath = NavigationPath()
    var musicPath = NavigationPath()
    var isStartupComplete = false
    var hasRenderedAuthenticatedContent = false

    init(services: AppServices) {
        self.services = services
        self.pages = MusicPages(client: services.client)
        self.youtube = YouTubeViewModelStore(client: services.youtubeClient)
        self.musicRoute = .item(SettingsManager.shared.launchNavigationItem)
    }

    private var source: AppSource {
        SettingsManager.shared.appSource
    }

    var canRefreshHome: Bool {
        self.source == .music ? self.musicRoute == .item(.home) : self.videoRoute == .home
    }

    func select(_ route: MusicRoute) {
        HapticService.navigation()
        guard route == self.musicRoute else {
            self.musicRoute = route
            return
        }
        self.popToRoot()
        if route == .item(.search) {
            self.focusSearchSoon()
        }
    }

    func show(_ item: NavigationItem, video: YouTubeNavigationItem) {
        if self.source == .video {
            self.videoRoute = video
        } else {
            self.musicRoute = .item(item)
        }
    }

    func activateSearch() {
        guard self.source == .music else {
            self.videoRoute = .search
            return
        }
        self.musicRoute = .item(.search)
        self.popToRoot()
        self.focusSearchSoon()
    }

    func presentCommandBar() {
        guard self.supportsCommandBar else { return }
        self.isCommandBarPresented = true
    }

    var supportsCommandBar: Bool {
        Self.platformSupportsCommandBar && self.source == .music && self.services.auth.hasPersonalAccount
    }

    static var platformSupportsCommandBar: Bool {
        guard !SettingsManager.shared.useLegacyMacOS15UI, #available(macOS 26.0, *) else { return false }
        return true
    }

    func activatePodcasts(for accountId: String?) {
        if let accountId {
            self.services.podcasts.activateAccount(accountId)
        }
        self.pages.podcasts.configure(availabilityService: self.services.podcasts, accountId: accountId)
    }

    func refreshHome() async {
        guard self.canRefreshHome else { return }
        if self.source == .music {
            await self.pages.home.refresh()
        } else {
            await self.youtube.home.refresh()
        }
    }

    func rebuildPages(accountId: String? = nil) {
        LibraryMutationActions.cancelAllPendingLibraryMutations()
        let pages = MusicPages(client: self.services.client)
        let accounts = self.services.accounts
        pages.podcasts.configure(availabilityService: self.services.podcasts, accountId: accountId)
        pages.library.activateAccountScope(accounts.currentAccountScopeID)
        self.pages = pages
        self.likedMusicPath = NavigationPath()
        self.musicPath = NavigationPath()
    }

    func rebuildForLanguageChange() {
        self.rebuildPages(accountId: self.services.accounts.currentAccount?.id)
        self.youtube = YouTubeViewModelStore(client: self.services.youtubeClient)
    }

    func normalizeGuestSelections() {
        switch self.musicRoute {
        case let .item(item) where item.requiresSignIn: self.musicRoute = .item(.home)
        case .pinned: self.musicRoute = nil
        default: break
        }
        if self.videoRoute?.requiresSignIn == true {
            self.videoRoute = .home
        }
    }

    func presentWhatsNew(respectingPresentedVersions: Bool = true) async {
        let version = WhatsNew.Version.current()
        let whatsNew = await WhatsNewProvider.fetchWhatsNew(for: version, respectingPresentedVersions: respectingPresentedVersions)
        guard let whatsNew else { return }
        self.sheet = .whatsNew(whatsNew, requested: version)
    }

    func dismissWhatsNew(requested version: WhatsNew.Version) {
        WhatsNewVersionStore().markPresented(version)
        self.sheet = nil
    }

    private func popToRoot() {
        if self.musicRoute == .item(.likedMusic) {
            self.likedMusicPath = NavigationPath()
        } else {
            self.musicPath = NavigationPath()
        }
    }

    private func focusSearchSoon() {
        Task {
            try? await Task.sleep(for: .milliseconds(100))
            self.searchFocusTrigger = true
        }
    }
}

extension EnvironmentValues {
    @Entry var usesLegacyMacOS15UI = false
    @Entry var libraryViewModel: LibraryViewModel?
    @Entry var onPlaylistDeleted: (() -> Void)?
}
