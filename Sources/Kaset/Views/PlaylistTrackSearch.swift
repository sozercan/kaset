import SwiftUI

enum PlaylistRows {
    case all
    case matches([Int])

    var matchCount: Int? {
        if case let .matches(indices) = self { return indices.count }
        return nil
    }
}

struct PlaylistTrackSearch<Header: View, Rows: View>: View {
    let source: PlaylistTrackFilter.Source
    let model: PlaylistDetailViewModel
    @Binding var query: String
    @ViewBuilder let header: (PlaylistRows, Bool) -> Header
    @ViewBuilder let rows: (PlaylistRows) -> Rows

    private struct Request: Equatable {
        let query: String
        let source: PlaylistTrackFilter.Source
    }

    @State private var filter = PlaylistTrackFilter()
    @State private var result: (request: Request, matches: [Int])?

    var body: some View {
        let text = self.query.trimmingCharacters(in: .whitespacesAndNewlines)
        let request = text.isEmpty ? nil : Request(query: text, source: self.source)
        let ready = request == nil || self.result?.request == request
        let appending = self.result?.request.query == text && (self.result?.request.source.tracks.count ?? 0) < self.source.tracks.count
        let visible: PlaylistRows = request == nil ? .all : .matches(ready || appending ? self.result?.matches ?? [] : [])
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                self.header(visible, ready)
                if let request, ready, visible.matchCount == 0, !self.model.hasMore, !self.model.paginationInterrupted {
                    ContentUnavailableView.search(text: request.query)
                }
                self.rows(visible).disabled(!ready)
                if !ready {
                    ProgressView().frame(maxWidth: .infinity)
                } else if request != nil {
                    self.footer
                }
            }
            .padding(.vertical, 24)
            .detailScrollContentInset()
            .deepColorText()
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
                if self.model.paginationInterrupted {
                    Text("Not all tracks loaded. Results may be incomplete.")
                        .foregroundStyle(.secondary)
                } else if self.model.loadingState != .loadingMore {
                    Button(String(localized: "Load More")) { Task { await self.model.loadSearchPages() } }
                        .buttonStyle(.link)
                        .accessibilityHint(String(localized: "Not all tracks loaded. Results may be incomplete."))
                }
            }
            .padding()
            .frame(maxWidth: .infinity)
        }
    }
}
