import SwiftUI

enum PlaylistRows {
    case all
    case matches([Int])
}

struct PlaylistTrackSearch<Rows: View>: View {
    let source: PlaylistTrackFilter.Source
    let model: PlaylistDetailViewModel
    let close: () -> Void
    @ViewBuilder let rows: (PlaylistRows) -> Rows

    private struct Request: Equatable {
        let query: String
        let source: PlaylistTrackFilter.Source
    }

    @State private var filter = PlaylistTrackFilter()
    @State private var query = ""
    @State private var result: (request: Request, matches: [Int])?
    @FocusState private var focused: Bool

    var body: some View {
        let request = Request(query: self.query.trimmingCharacters(in: .whitespacesAndNewlines), source: self.source)
        HStack {
            TextField(String(localized: "Find in playlist"), text: self.$query)
                .textFieldStyle(.roundedBorder)
                .focused(self.$focused)
                .onExitCommand(perform: self.close)
                .accessibilityLabel(self.query.isEmpty ? String(localized: "Find in playlist") : String(localized: "Edit search"))
                .accessibilityIdentifier(AccessibilityID.Playlist.searchField)
            Button(String(localized: "Cancel"), action: self.close)
        }
        .padding(.bottom, 12)
        .task { self.focused = true }
        if request.query.isEmpty {
            self.rows(.all)
        } else {
            let previous = self.result.flatMap { $0.request.query == request.query && self.source.extends($0.request.source) ? $0 : nil }
            let ready = previous?.request.source.tracks.count == self.source.tracks.count
            if ready, previous?.matches.isEmpty == true, !self.model.hasMore, !self.model.paginationInterrupted {
                ContentUnavailableView.search(text: request.query)
            }
            self.rows(.matches(previous?.matches ?? []))
            if ready {
                self.footer
            } else {
                ProgressView().frame(maxWidth: .infinity)
                    .task(id: request) { await self.search(request) }
            }
        }
    }

    private func search(_ request: Request) async {
        do {
            if request.query != self.result?.request.query { try await Task.sleep(for: .milliseconds(120)) }
            let matches = try await self.filter.matches(request.source, query: request.query)
            try Task.checkCancellation()
            self.result = (request, matches)
        } catch is CancellationError {
            return
        } catch {
            DiagnosticsLogger.app.error("Playlist filtering failed: \(error.localizedDescription)")
        }
    }

    @ViewBuilder private var footer: some View {
        if self.model.hasMore || self.model.paginationInterrupted {
            VStack {
                Text("Not all tracks loaded. Results may be incomplete.")
                    .foregroundStyle(.secondary)
                if self.model.hasMore {
                    Button(String(localized: "Load More")) { Task { await self.model.loadMore() } }
                        .disabled(self.model.loadingState == .loadingMore)
                }
            }
            .padding()
            .frame(maxWidth: .infinity)
        }
    }
}
