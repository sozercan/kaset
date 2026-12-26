import FoundationModels
import SwiftUI

@available(macOS 26.0, *)
struct LyricsView: View {
    @Environment(PlayerService.self) private var playerService
    @Environment(SyncedLyricsService.self) private var syncedLyricsService

    let client: any YTMusicClientProtocol
    var showsHeader = true
    var preferredWidth: CGFloat? = 280
    var showsPanel = true

    @State private var explainer = LyricsExplainer()

    @Namespace private var lyricsNamespace

    var body: some View {
        CompatGlassContainer(spacing: 0) {
            VStack(spacing: 0) {
                if self.showsHeader {
                    self.headerView

                    Divider()
                        .opacity(0.3)
                }

                self.contentView
            }
            .frame(width: self.preferredWidth)
            .compatGlass(interactive: true, in: .rect(cornerRadius: 20), isEnabled: self.showsPanel)
            .compatGlassID("lyricsPanel", in: self.lyricsNamespace)
        }
        .compatGlassTransition(.materialize)
        .task(id: [self.playerService.currentTrack?.videoId, self.playerService.currentTrack?.title]) {
            self.explainer.reset()
            if let track = self.playerService.currentTrack {
                await self.syncedLyricsService.load(track, client: self.client)
            }
        }
        .onChange(of: self.syncedLyricsService.currentLyrics) { _, newLyrics in
            self.updateLyricsTimeline(for: newLyrics)
        }
        .onDisappear {
            self.playerService.lyricsTimeline.releaseLease()
        }
        .onAppear {
            self.playerService.lyricsTimeline.acquireLease()
            self.updateLyricsTimeline(for: self.syncedLyricsService.currentLyrics)
        }
        .accessibilityIdentifier(AccessibilityID.Lyrics.panel)
    }

    private func updateLyricsTimeline(for result: LyricResult) {
        if case let .synced(synced) = result {
            self.playerService.currentLyricsLineIndex = nil
            self.playerService.currentLyricsDisplayTimeMs = nil
            self.playerService.lyricsTimeline.start(lineRanges: synced.lineRanges)
        } else {
            self.playerService.lyricsTimeline.stop()
            self.playerService.currentLyricsLineIndex = nil
            self.playerService.currentLyricsDisplayTimeMs = nil
        }
    }

    private var headerView: some View {
        HStack {
            Text(String(localized: "Lyrics"))
                .font(.headline)
                .foregroundStyle(.primary)
            Spacer()

            if self.syncedLyricsService.currentLyrics.isAvailable {
                Button {
                    guard let track = self.playerService.currentTrack else { return }
                    Task { await self.explainer.toggle(lyrics: self.syncedLyricsService.currentLyrics, track: track) }
                } label: {
                    if self.explainer.isExplaining {
                        ProgressView()
                            .controlSize(.small)
                            .scaleEffect(0.6)
                            .frame(width: 10, height: 10)
                    } else {
                        Image(systemName: self.explainer.isShown ? "sparkles.rectangle.stack.fill" : "sparkles")
                    }
                }
                .buttonStyle(.plain)
                .foregroundStyle(self.explainer.isShown ? .purple : .secondary)
                .help(String(localized: "Explain lyrics with AI"))
                .accessibilityLabel(self.explainer.isShown ? String(localized: "Hide lyrics explanation") : String(localized: "Explain lyrics with AI"))
                .requiresIntelligence()
                .disabled(self.explainer.isExplaining)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
    }

    @ViewBuilder
    private var contentView: some View {
        if self.playerService.currentTrack == nil {
            self.noTrackPlayingView
        } else if self.syncedLyricsService.isLoading {
            self.loadingView
        } else {
            switch self.syncedLyricsService.currentLyrics {
            case let .synced(synced):
                self.syncedLyricsContentView(synced)
            case let .plain(plain):
                self.plainLyricsContentView(plain)
            case .unavailable:
                self.noLyricsView
            }
        }
    }

    private var loadingView: some View {
        VStack(spacing: 16) {
            ProgressView()
                .controlSize(.regular)
                .frame(width: 20, height: 20)
            Text("Loading lyrics...", comment: "Lyrics panel loading state")
                .font(.subheadline)
                .foregroundStyle(.artworkSecondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func syncedLyricsContentView(_ synced: SyncedLyrics) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if self.hasExplanationPanel {
                ScrollView {
                    self.explanationView
                }
                .frame(maxHeight: 200)
                Divider().opacity(0.3)
            }

            SyncedLyricsDisplayView(
                lyrics: synced,
                currentLineIndex: self.playerService.currentLyricsLineIndex,
                displayTimeMs: self.playerService.currentLyricsDisplayTimeMs,
                onSeek: { timeMs in
                    Task { await self.playerService.seek(to: Double(timeMs) / 1000.0) }
                }
            )
            .background(Color.clear)
        }
    }

    private func plainLyricsContentView(_ lyrics: Lyrics) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if self.hasExplanationContent {
                    self.explanationView
                    Divider()
                        .padding(.vertical, 12)
                }

                Text(lyrics.text)
                    .font(.system(size: self.showsPanel ? 15 : 20, weight: self.showsPanel ? .medium : .semibold))
                    .lineSpacing(self.showsPanel ? 8 : 12)
                    .foregroundStyle(self.showsPanel ? .artworkPrimary : .artworkSecondary)
                    .multilineTextAlignment(self.showsPanel ? .leading : .center)
                    .frame(maxWidth: .infinity, alignment: self.showsPanel ? .leading : .center)
                    .textSelection(.enabled)
                    .padding(.horizontal, self.showsPanel ? 16 : 24)
                    .padding(.vertical, 20)

                if let source = lyrics.source {
                    Divider()
                        .padding(.horizontal, 16)

                    Text(source)
                        .font(.caption)
                        .foregroundStyle(.artworkTertiary)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                }
            }
        }
    }

    private var explanationView: some View {
        LyricsExplanationView(state: self.explainer.state) {
            guard let track = self.playerService.currentTrack else { return }
            Task { await self.explainer.explain(lyrics: self.syncedLyricsService.currentLyrics, track: track) }
        }
    }

    private var hasExplanationPanel: Bool {
        switch self.explainer.state {
        case .idle, .explained(_, isShown: false): false
        case .explaining, .explained, .failed: true
        }
    }

    private var hasExplanationContent: Bool {
        if case .explaining(nil) = self.explainer.state {
            return false
        }
        return self.hasExplanationPanel
    }

    private var noLyricsView: some View {
        VStack(spacing: 12) {
            Image(systemName: "music.note")
                .font(.system(size: 40))
                .foregroundStyle(.artworkTertiary)

            Text(String(localized: "No Lyrics Available"))
                .font(.headline)
                .foregroundStyle(.artworkSecondary)

            Text("There aren't any lyrics available for this song.", comment: "Lyrics unavailable message")
                .font(.subheadline)
                .foregroundStyle(.artworkTertiary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var noTrackPlayingView: some View {
        VStack(spacing: 12) {
            Image(systemName: "play.circle")
                .font(.system(size: 40))
                .foregroundStyle(.artworkTertiary)

            Text(String(localized: "No Song Playing"))
                .font(.headline)
                .foregroundStyle(.artworkSecondary)

            Text("Play a song to view its lyrics here.", comment: "No song playing lyrics message")
                .font(.subheadline)
                .foregroundStyle(.artworkTertiary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

@available(macOS 26.0, *)
#Preview {
    let authService = AuthService()
    let client = YTMusicClient(authService: authService, webKitManager: .shared)
    LyricsView(client: client)
        .environment(PlayerService())
        .frame(height: 600)
}
