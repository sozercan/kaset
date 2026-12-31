import SwiftUI

enum PlaylistRows {
    case all
    case matches([Int])
}

struct PlaylistTrackSearch<Rows: View>: View {
    let fields: [PlaylistTrackFilter.Fields]
    let model: PlaylistDetailViewModel
    let close: () -> Void
    @ViewBuilder let rows: (PlaylistRows) -> Rows

    private struct Request: Equatable {
        let fields: [PlaylistTrackFilter.Fields]
        let query: String
    }

    @State private var filter = PlaylistTrackFilter()
    @State private var query = ""
    @State private var result: (request: Request, matches: [Int])?
    @FocusState private var focused: Bool

    var body: some View {
        let request = Request(fields: self.fields, query: self.query.trimmingCharacters(in: .whitespacesAndNewlines))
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
        .task(id: request) {
            guard !request.query.isEmpty else {
                self.result = nil
                return
            }
            do {
                try await Task.sleep(for: .milliseconds(120))
                let matches = try await self.filter.matches(request.fields, query: request.query)
                try Task.checkCancellation()
                self.result = (request, matches)
            } catch is CancellationError {
                return
            } catch {
                DiagnosticsLogger.app.error("Playlist filtering failed: \(error.localizedDescription)")
            }
        }
        if request.query.isEmpty {
            self.rows(.all)
        } else if let result, result.request == request {
            if result.matches.isEmpty, !self.model.hasMore, !self.model.paginationInterrupted {
                ContentUnavailableView.search(text: request.query)
            }
            self.rows(.matches(result.matches))
            self.footer
        } else {
            ProgressView().frame(maxWidth: .infinity)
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
