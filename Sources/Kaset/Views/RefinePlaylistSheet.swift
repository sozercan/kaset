import FoundationModels
import SwiftUI

@available(macOS 26.0, *)
struct RefinePlaylistSheet: View {
    let tracks: [Song]
    let canApplyRemovals: Bool
    let onApplyRemovals: ([String]) async -> PlaylistDetailView.RefinementRemovalOutcome

    @Environment(\.dismiss) private var dismiss
    @State private var promptText = ""
    @State private var isProcessing = false
    @State private var isApplying = false
    @State private var changes: PlaylistChanges?
    @State private var partialChanges: PlaylistChanges.PartiallyGenerated?
    @State private var errorMessage: String?
    @FocusState private var isPromptFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(String(localized: "Refine Playlist")).font(.headline)
                Spacer()
                Button { self.dismiss() } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .disabled(self.isApplying)
                .accessibilityLabel(String(localized: "Close"))
            }
            .padding()
            Divider()
            if self.isProcessing, let partial = self.partialChanges {
                self.streamingChangesView(partial)
            } else if self.isProcessing {
                VStack(spacing: 16) {
                    ProgressView().controlSize(.regular).frame(width: 20, height: 20)
                    Text(String(localized: "Analyzing playlist...")).font(.subheadline).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let changes = self.changes {
                self.changesView(changes)
            } else {
                self.promptView
            }
        }
        .frame(width: 500, height: 400)
        .interactiveDismissDisabled(self.isApplying)
        .onAppear { self.isPromptFocused = true }
    }

    private func removalRows(_ videoIds: [String]) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                if !videoIds.isEmpty {
                    Text(String(localized: "Suggested Removals"))
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .textCase(.uppercase)
                }
                ForEach(videoIds, id: \.self) { videoId in
                    if let track = self.tracks.first(where: { $0.videoId == videoId }) {
                        HStack {
                            Image(systemName: "minus.circle.fill").foregroundStyle(.red)
                            Text(track.title).lineLimit(1)
                            Spacer()
                            Text(track.artistsDisplay).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        .padding(.vertical, 4)
                    }
                }
                if let changes = self.changes, changes.removals.isEmpty, changes.reorderedIds.isEmpty {
                    Text(String(localized: "No changes suggested. The playlist looks good!")).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal)
        }
    }

    private func streamingChangesView(_ partial: PlaylistChanges.PartiallyGenerated) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small).scaleEffect(0.6).frame(width: 10, height: 10)
                if let reasoning = partial.reasoning {
                    Text(reasoning).font(.subheadline).foregroundStyle(.secondary)
                } else {
                    Text(String(localized: "Analyzing...")).font(.subheadline).foregroundStyle(.tertiary)
                }
            }
            .padding(.horizontal)
            Divider()
            self.removalRows(partial.removals ?? [])
            Spacer()
            HStack {
                Spacer()
                Text(String(localized: "Processing...")).font(.caption).foregroundStyle(.tertiary)
            }
            .padding()
        }
    }

    private var promptView: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(String(localized: "What would you like to change?")).font(.subheadline).foregroundStyle(.secondary)
            TextField("e.g., Remove slow songs, reorder by energy...", text: self.$promptText, axis: .vertical)
                .textFieldStyle(.roundedBorder)
                .lineLimit(3 ... 5)
                .focused(self.$isPromptFocused)
            self.errorText
            self.suggestions
            Spacer()
            HStack {
                Spacer()
                Button(String(localized: "Cancel")) { self.dismiss() }
                    .keyboardShortcut(.escape)
                Button(String(localized: "Refine")) {
                    Task { await self.refine(prompt: self.promptText) }
                }
                .buttonStyle(.glassProminent)
                .disabled(self.promptText.trimmingCharacters(in: .whitespaces).isEmpty)
                .keyboardShortcut(.return)
            }
        }
        .padding()
    }

    private var suggestions: some View {
        HStack(spacing: 12) {
            ForEach(["Remove duplicates", "Make it more upbeat", "Better flow"], id: \.self) { suggestion in
                Button {
                    self.promptText = suggestion
                } label: {
                    Text(suggestion)
                        .font(.caption)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(.quaternary)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
    }

    @ViewBuilder
    private var errorText: some View {
        if let errorMessage {
            Text(errorMessage).font(.caption).foregroundStyle(.red)
        }
    }

    private func changesView(_ changes: PlaylistChanges) -> some View {
        let removableIds = changes.removals.filter { videoId in
            self.tracks.contains { $0.videoId == videoId && $0.playlistSetVideoId != nil }
        }
        return VStack(alignment: .leading, spacing: 16) {
            Text(changes.reasoning).font(.subheadline).foregroundStyle(.secondary).padding(.horizontal)
            Divider()
            self.removalRows(changes.removals)
            self.errorText.padding(.horizontal)
            Divider()
            HStack {
                Button(String(localized: "Try Again")) {
                    self.changes = nil
                    self.errorMessage = nil
                }
                .disabled(self.isApplying)
                Spacer()
                Button(String(localized: "Close")) { self.dismiss() }
                    .keyboardShortcut(.escape)
                    .disabled(self.isApplying)
                if self.canApplyRemovals, !removableIds.isEmpty {
                    Button(self.isApplying ? String(localized: "Applying...") : String(localized: "Remove Suggested Tracks")) {
                        Task { await self.apply(removableIds, changes: changes) }
                    }
                    .buttonStyle(.glassProminent)
                    .disabled(self.isApplying)
                }
            }
            .padding()
        }
    }

    private func apply(_ removals: [String], changes: PlaylistChanges) async {
        self.isApplying = true
        let outcome = await self.onApplyRemovals(removals)
        self.isApplying = false
        guard !outcome.cancelled, let message = outcome.errorMessage else {
            self.dismiss()
            return
        }
        self.changes = PlaylistChanges(
            removals: outcome.remainingRemovals,
            reorderedIds: changes.reorderedIds,
            reasoning: changes.reasoning
        )
        self.errorMessage = message
    }

    private func refine(prompt: String) async {
        self.isProcessing = true
        self.errorMessage = nil
        self.changes = nil
        self.partialChanges = nil
        defer {
            self.partialChanges = nil
            self.isProcessing = false
        }
        let version = FoundationModelsPromptVersion.current
        let instructions = FoundationModelsPromptLibrary.playlistRefinementInstructions(version: version)
        guard let session = FoundationModelsService.shared.createAnalysisSession(instructions: instructions) else {
            self.errorMessage = String(localized: "Apple Intelligence is not available")
            return
        }
        let userPrompt = await self.fittedPrompt(prompt, instructions: instructions, version: version)
        do {
            for try await snapshot in session.streamResponse(to: userPrompt, generating: PlaylistChanges.self) {
                self.partialChanges = snapshot.content
            }
            if let final = self.partialChanges, let removals = final.removals, let reasoning = final.reasoning {
                self.changes = PlaylistChanges(removals: removals, reorderedIds: final.reorderedIds ?? [], reasoning: reasoning)
                    .normalized(forOriginalTrackIds: self.tracks.map(\.videoId))
                DiagnosticsLogger.ai.info("Got playlist changes: \(removals.count) removals")
            }
        } catch {
            self.errorMessage = AIError.message(for: error, context: "playlist refinement")
        }
    }

    private func fittedPrompt(_ request: String, instructions: String, version: FoundationModelsPromptVersion) async -> String {
        let total = self.tracks.count
        let lines = FoundationModelsPromptLibrary.playlistTrackLines(from: self.tracks, limit: min(total, 25))
        let limit = await FoundationModelsService.shared.fittedLineCount(
            context: "playlist refinement",
            instructions: instructions,
            lines: lines,
            generationSchema: PlaylistChanges.generationSchema
        ) { candidate in
            FoundationModelsPromptLibrary.playlistRefinementPrompt(
                trackList: candidate.joined(separator: "\n"),
                totalTracks: total,
                shownTracks: candidate.count,
                request: request,
                version: version
            )
        }
        let trackList = lines.prefix(limit).joined(separator: "\n")
        let prompt = { (request: String) in
            FoundationModelsPromptLibrary.playlistRefinementPrompt(
                trackList: trackList,
                totalTracks: total,
                shownTracks: limit,
                request: request,
                version: version
            )
        }
        let fittedRequest = await FoundationModelsService.shared.fittedPromptContent(
            context: "playlist refinement request",
            instructions: instructions,
            content: request,
            generationSchema: PlaylistChanges.generationSchema,
            promptBuilder: prompt
        )
        return prompt(fittedRequest)
    }
}
