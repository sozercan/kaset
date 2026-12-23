import SwiftUI

struct MainWindow: View {
    private enum Stage {
        case unavailable, preparing, ready
    }

    nonisolated static func shouldMountPersistentPlayer(
        isLoggedIn: Bool,
        pendingVideoId: String?,
        isPendingRestoredLoadDeferred: Bool,
        showVideo: Bool,
        includesMusic: Bool = true
    ) -> Bool {
        includesMusic && !showVideo && (isLoggedIn || (!isPendingRestoredLoadDeferred && pendingVideoId != nil))
    }

    @Bindable var model: MainWindowModel
    @Environment(\.usesLegacyMacOS15UI) private var usesLegacyMacOS15UI
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var settings = SettingsManager.shared
    @State private var failOpenIdentity: UInt64?

    private var auth: AuthService {
        self.model.services.auth
    }

    private var player: PlayerService {
        self.model.services.player
    }

    private var isMusic: Bool {
        self.settings.appSource == .music
    }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            self.content
                .toolbarBackgroundVisibility(self.hidesToolbarBackground ? .hidden : .automatic, for: .windowToolbar)
            if self.mountsPersistentPlayer {
                PersistentPlayerView(videoId: self.player.pendingPlayVideoId, isExpanded: false)
                    .frame(width: 1, height: 1)
                    .opacity(0)
                    .allowsHitTesting(false)
                    .transaction { $0.animation = nil }
            }
        }
        .sheet(item: self.$model.sheet) { sheet in
            Group {
                switch sheet {
                case .login:
                    LoginSheet()
                case let .whatsNew(whatsNew, requested):
                    WhatsNewView(whatsNew: whatsNew) { self.model.dismissWhatsNew(requested: requested) }
                }
            }
            .withoutDeepColor()
        }
        .environment(\.navigationSwipeBackSuspended, self.showsCommandBar)
        .overlay { self.commandBarOverlay }
        .overlay(alignment: .top) {
            AccountErrorToast()
                .padding(.top, 60)
        }
        .frame(minWidth: MainWindowLayout.minimumWidth, minHeight: MainWindowLayout.minimumHeight)
        .deepColorScope(.window(self.settings.appSource))
        .environment(\.sidebarNavigationReselectGenerations, self.$model.reselectGenerations)
        .task(id: self.accountResolutionGate) {
            self.failOpenIdentity = nil
            guard let identity = self.accountResolutionGate else { return }
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            self.failOpenIdentity = identity
        }
        .onChange(of: self.stage == .ready && self.auth.hasPersonalAccount, initial: true) { _, rendered in
            if rendered {
                self.model.hasRenderedAuthenticatedContent = true
            }
        }
        .modifier(SessionLifecycle(model: self.model))
    }

    @ViewBuilder private var content: some View {
        switch self.stage {
        case .unavailable:
            SignInRequiredView(
                title: String(localized: "Sign-In Temporarily Unavailable"),
                message: String(localized: "Kaset could not read saved sign-in data. Retry to restore your session.")
            )
        case .ready:
            self.mainContent
        case .preparing:
            VStack(spacing: 16) {
                CassetteIcon(size: 60)
                    .foregroundStyle(.tint)
                ProgressView()
                    .controlSize(.regular)
                    .frame(width: 20, height: 20)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .withoutDeepColor()
        }
    }

    private var stage: Stage {
        switch self.auth.phase {
        case .initializing:
            .preparing
        case .restoreUnavailable, .signingIn(_, from: .restoreUnavailable):
            .unavailable
        case .cleanupRequired, .signedOut, .signingIn, .signedIn(_, guest: true):
            self.model.isStartupComplete ? .ready : .preparing
        case .signedIn(_, guest: false):
            self.isAccountSettled ? .ready : .preparing
        }
    }

    private var isAccountSettled: Bool {
        UITestConfig.isUITestMode
            || self.model.services.accounts.didCompleteAccountResolution
            || self.failOpenIdentity == self.auth.accountIdentityGeneration
    }

    private var accountResolutionGate: UInt64? {
        guard self.auth.hasPersonalAccount, !self.model.services.accounts.didCompleteAccountResolution else { return nil }
        return self.auth.accountIdentityGeneration
    }

    private var mountsPersistentPlayer: Bool {
        self.player.nativeAudio == nil && self.stage != .unavailable && !self.player.shouldHostPlaybackInMiniPlayer && Self.shouldMountPersistentPlayer(
            isLoggedIn: self.auth.isSignedIn,
            pendingVideoId: self.player.pendingPlayVideoId,
            isPendingRestoredLoadDeferred: self.player.isPendingRestoredLoadDeferred,
            showVideo: self.player.showVideo,
            includesMusic: self.settings.appExperience.includesMusic
        )
    }

    private var usesProgressiveBlur: Bool {
        self.settings.progressiveBlurEnabled
            && ProgressiveBlur.Availability.current(reduceTransparency: self.reduceTransparency) == .available
    }

    private var hidesToolbarBackground: Bool {
        self.settings.deepColorMatchEnabled || self.usesProgressiveBlur
    }

    private var isShowingFullScreenPlayer: Bool {
        self.player.showFullScreenPlayer && self.isMusic
    }

    private var showsCommandBar: Bool {
        self.model.isCommandBarPresented && self.model.supportsCommandBar
    }

    private var mainContent: some View {
        ZStack(alignment: .trailing) {
            NavigationSplitView {
                ZStack {
                    if self.isMusic {
                        Sidebar(model: self.model)
                    } else {
                        YouTubeSidebar(selection: self.$model.videoRoute) { _ in
                            self.model.youtube.navigationPath = NavigationPath()
                        }
                    }
                }
                .safeAreaInset(edge: .bottom, spacing: 0) { SidebarFooterView() }
                .navigationSplitViewColumnWidth(min: 200, ideal: 220, max: 300)
            } detail: {
                if self.isMusic {
                    MusicDetail(model: self.model)
                } else {
                    YouTubeContentView(selection: self.model.videoRoute, store: self.model.youtube)
                }
            }
            .id(ObjectIdentifier(self.model.pages))
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            self.sidePanel

            if self.isShowingFullScreenPlayer {
                FullScreenPlayerView()
                    .deepColorScope(.nowPlaying)
                    .ignoresSafeArea()
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .zIndex(1)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: self.player.showLyrics)
        .animation(.easeInOut(duration: 0.25), value: self.player.showQueue)
        .environment(\.usesProgressiveBlur, self.usesProgressiveBlur)
        .toolbar(self.isShowingFullScreenPlayer ? .hidden : .automatic, for: .windowToolbar)
        .toolbar {
            if self.model.supportsCommandBar {
                ToolbarItem(placement: .primaryAction) {
                    Button(action: self.model.presentCommandBar) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 14))
                            .foregroundStyle(.primary)
                    }
                    .keyboardShortcut("k", modifiers: .command)
                    .help(String(localized: "Open Command Bar (⌘K)"))
                    .accessibilityIdentifier(AccessibilityID.MainWindow.aiButton)
                }
            }
        }
    }

    @ViewBuilder private var sidePanel: some View {
        if self.isMusic, self.player.showLyrics || self.player.showQueue {
            VStack {
                Spacer()
                Group {
                    if self.player.showLyrics {
                        if !self.usesLegacyMacOS15UI, #available(macOS 26.0, *) {
                            LyricsView(client: self.model.services.client)
                        } else {
                            SimpleLyricsView(client: self.model.services.client)
                        }
                    } else if self.player.queueDisplayMode == .sidepanel {
                        QueueSidePanelView()
                    } else {
                        QueueView()
                    }
                }
                .frame(maxHeight: .infinity)
                .padding(.top, 12)
                .padding(.bottom, 76)
                .transition(.move(edge: .trailing).combined(with: .opacity))
                Spacer()
            }
            .padding(.trailing, 16)
        }
    }

    @ViewBuilder private var commandBarOverlay: some View {
        if self.showsCommandBar, #available(macOS 26.0, *) {
            ZStack {
                Rectangle()
                    .fill(.clear)
                    .contentShape(Rectangle())
                    .ignoresSafeArea()
                    .accessibilityIdentifier(AccessibilityID.MainWindow.commandBarOverlay)
                    .onTapGesture { self.model.isCommandBarPresented = false }
                CommandBarView(
                    client: self.model.services.client,
                    playerService: self.player,
                    isPresented: self.$model.isCommandBarPresented,
                    navigationSelection: self.$model.selectedItem,
                    searchFocusTrigger: self.$model.searchFocusTrigger,
                    sidebarNavigationReselectGenerations: self.$model.reselectGenerations,
                    searchViewModel: self.model.pages.search
                )
                .transition(.opacity.combined(with: .scale(scale: 0.95)))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .padding(.top, MainWindowLayout.aiTaskSurfaceTopPadding)
            }
            .animation(.easeInOut(duration: 0.15), value: self.model.isCommandBarPresented)
        }
    }
}
