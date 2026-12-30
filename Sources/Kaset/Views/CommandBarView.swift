import SwiftUI

@available(macOS 26.0, *)
struct CommandBarView: View {
    let playerService: PlayerService

    @State private var viewModel: CommandBarViewModel
    @FocusState private var isInputFocused: Bool
    @Namespace private var commandBarNamespace

    init(
        client: any YTMusicClientProtocol,
        playerService: PlayerService,
        isPresented: Binding<Bool>,
        navigationSelection: Binding<NavigationItem?>,
        searchFocusTrigger: Binding<Bool>,
        sidebarNavigationReselectGenerations: Binding<[NavigationItem: Int]> = .constant([:]),
        searchViewModel: SearchViewModel? = nil
    ) {
        self.playerService = playerService
        self._viewModel = State(initialValue: CommandBarViewModel(
            executor: CommandExecutor(client: client, playerService: playerService),
            searchRouter: { query in
                let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
                if navigationSelection.wrappedValue == .search {
                    sidebarNavigationReselectGenerations.wrappedValue[.search, default: 0] += 1
                }
                navigationSelection.wrappedValue = .search
                searchViewModel?.selectedFilter = .all
                searchViewModel?.query = query
                if !query.isEmpty {
                    searchViewModel?.searchImmediately()
                }
                isPresented.wrappedValue = false
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(100))
                    searchFocusTrigger.wrappedValue = true
                }
            },
            dismissAction: {
                isPresented.wrappedValue = false
            }
        ))
    }

    var body: some View {
        CompatGlassContainer(spacing: 0) {
            VStack(spacing: 0) {
                self.inputRow
                Divider()
                    .opacity(0.3)
                switch self.viewModel.message {
                case let .error(error):
                    self.messageRow(error, icon: "exclamationmark.triangle.fill", tint: .orange, style: .secondary)
                case let .result(result):
                    self.messageRow(result, icon: "checkmark.circle.fill", tint: .green, style: .primary)
                case nil:
                    self.suggestionsView(isDisabled: self.viewModel.activity != .idle)
                }
            }
            .frame(width: 500)
            .compatGlass(interactive: true, in: .rect(cornerRadius: 20))
            .compatGlassID("commandBar", in: self.commandBarNamespace)
        }
        .compatGlassTransition(.materialize)
        .task {
            self.viewModel.handleAppear()
            await Task.yield()
            guard !Task.isCancelled else { return }
            self.isInputFocused = true
        }
        .onDisappear {
            self.viewModel.cancelActiveRequest()
        }
        .onExitCommand {
            self.viewModel.dismiss()
        }
    }

    private var inputRow: some View {
        @Bindable var viewModel = self.viewModel
        return HStack(spacing: 12) {
            Image(systemName: "sparkles")
                .windowFont(size: 16)
                .foregroundStyle(.tint)

            TextField(String(localized: "Ask anything about music..."), text: $viewModel.inputText)
                .textFieldStyle(.plain)
                .windowFont(size: 16)
                .focused(self.$isInputFocused)
                .accessibilityIdentifier(AccessibilityID.MainWindow.commandBarInput)
                .onSubmit {
                    viewModel.submit()
                }
                .disabled(viewModel.activity != .idle)

            if viewModel.activity == .processing {
                ProgressView()
                    .controlSize(.small)
                    .scaleEffect(0.7)
                    .frame(width: 11, height: 11)
            } else if !viewModel.inputText.isEmpty {
                Button {
                    viewModel.inputText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(String(localized: "Clear input"))
                .disabled(viewModel.activity != .idle)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
    }

    private func messageRow(_ text: String, icon: String, tint: Color, style: HierarchicalShapeStyle) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: icon)
                .foregroundStyle(tint)

            Text(text)
                .windowFont(.subheadline)
                .foregroundStyle(style)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)

            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 16)
    }

    private func suggestionsView(isDisabled: Bool) -> some View {
        let suggestions = self.suggestions
        return VStack(alignment: .leading, spacing: 10) {
            Text(suggestions.header)
                .windowFont(.caption)
                .foregroundStyle(.tertiary)

            ForEach(suggestions.rows, id: \.self) { row in
                HStack(spacing: 8) {
                    ForEach(row, id: \.self) { suggestion in
                        SuggestionChip(text: suggestion) {
                            self.viewModel.executeSuggestion(suggestion)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .disabled(isDisabled)
    }

    private var suggestions: (header: String, rows: [[String]]) {
        if let track = self.playerService.currentTrack {
            let artist = track.artists.first?.name ?? ""
            return (
                String(localized: "What would you like to do?"),
                [
                    [self.playerService.isPlaying ? "Pause" : "Resume", artist.isEmpty ? "Play more like this" : "Play more by \(artist)", "I like this"],
                    ["Add jazz to queue", "Skip this song", "What's in my queue?"],
                ]
            )
        }
        if !self.playerService.queue.isEmpty {
            return (
                String(localized: "What would you like to do with your queue?"),
                [["Play", "Shuffle my queue", "Clear queue"], ["Add more songs", "Play something different", "Start over"]]
            )
        }
        return (
            String(localized: "Try commands like:"),
            [["Play something chill", "Play top hits", "Shuffle my library"], ["Play upbeat music", "Workout playlist", "Something to focus"]]
        )
    }
}

@available(macOS 26.0, *)
private struct SuggestionChip: View {
    let text: String
    let action: () -> Void

    var body: some View {
        Button(action: self.action) {
            Text(self.text)
                .windowFont(.caption)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(.quaternary)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

@available(macOS 26.0, *)
#Preview {
    @Previewable @State var isPresented = true
    @Previewable @State var navigationSelection: NavigationItem?
    @Previewable @State var searchFocusTrigger = false
    let playerService = PlayerService()
    let authService = AuthService()
    let client = YTMusicClient(authService: authService, webKitManager: .shared)
    CommandBarView(
        client: client,
        playerService: playerService,
        isPresented: $isPresented,
        navigationSelection: $navigationSelection,
        searchFocusTrigger: $searchFocusTrigger
    )
    .padding(40)
    .frame(width: 600, height: 300)
}
