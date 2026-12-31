import SwiftUI

enum PlaylistRows {
    case all
    case matches([Int])
}

struct PlaylistTrackSearch<Header: View, Rows: View>: View {
    let source: PlaylistTrackFilter.Source
    let model: PlaylistDetailViewModel
    @Binding var isPresented: Bool
    @Binding var query: String
    @ViewBuilder let header: () -> Header
    @ViewBuilder let rows: (PlaylistRows) -> Rows

    private struct Request: Equatable {
        let query: String
        let source: PlaylistTrackFilter.Source
    }

    @State private var filter = PlaylistTrackFilter()
    @State private var result: (request: Request, matches: [Int])?
    @FocusState private var focused: Bool

    var body: some View {
        let text = self.isPresented ? self.query.trimmingCharacters(in: .whitespacesAndNewlines) : ""
        let request = text.isEmpty ? nil : Request(query: text, source: self.source)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                self.header()
                if self.isPresented { self.searchField }
                if let request { self.results(for: request) } else { self.rows(.all) }
            }
            .padding(.vertical, 24)
            .detailScrollContentInset()
            .deepColorText()
        }
        .onChange(of: self.isPresented) { _, presented in
            if !presented { self.query = "" }
        }
        .task(id: request) {
            if let request { await self.search(request) } else { self.result = nil }
        }
        .task(id: text) {
            guard !text.isEmpty, self.model.hasMore else { return }
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            await self.model.loadSearchPages()
        }
    }

    private var searchField: some View {
        HStack {
            TextField(String(localized: "Find in playlist"), text: self.$query)
                .textFieldStyle(.roundedBorder)
                .focused(self.$focused)
                .onExitCommand { self.isPresented = false }
                .accessibilityLabel(self.query.isEmpty ? String(localized: "Find in playlist") : String(localized: "Edit search"))
                .accessibilityIdentifier(AccessibilityID.Playlist.searchField)
            Button(String(localized: "Cancel")) { self.isPresented = false }
        }
        .padding(.bottom, 12)
        .onAppear { self.focused = true }
    }

    @ViewBuilder private func results(for request: Request) -> some View {
        let ready = self.result?.request == request
        let appending = self.result?.request.query == request.query && (self.result?.request.source.tracks.count ?? 0) < self.source.tracks.count
        if ready, self.result?.matches.isEmpty == true, !self.model.hasMore, !self.model.paginationInterrupted {
            ContentUnavailableView.search(text: request.query)
        }
        self.rows(.matches(ready || appending ? self.result?.matches ?? [] : []))
            .disabled(!ready)
        if ready {
            self.footer
        } else {
            ProgressView().frame(maxWidth: .infinity)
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
                    Button(String(localized: "Load More")) { Task { await self.model.loadSearchPages() } }
                        .disabled(self.model.loadingState == .loadingMore)
                }
            }
            .padding()
            .frame(maxWidth: .infinity)
        }
    }
}
