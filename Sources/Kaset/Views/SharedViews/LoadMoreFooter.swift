import SwiftUI

struct LoadMoreFooter: View {
    let isLoading: Bool
    let title: LocalizedStringResource
    let loadingTitle: LocalizedStringResource
    var autoLoad = false
    var autoLoadTrigger = 0
    let action: @MainActor () async -> Void

    @State private var attemptedTrigger: Int?
    @State private var isAttempting = false
    @State private var isVisible = false

    var body: some View {
        VStack(spacing: 0) {
            if self.isLoading || self.isAttempting || (self.autoLoad && self.attemptedTrigger != self.autoLoadTrigger) {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(self.loadingTitle)
                        .windowFont(.callout)
                        .foregroundStyle(.artworkSecondary)
                }
            } else {
                Button {
                    Task { await self.action() }
                } label: {
                    Label(self.title, systemImage: "arrow.down.circle")
                }
                .buttonStyle(.borderless)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, DetailContentLayout.horizontalInset)
        .padding(.vertical, 12)
        .onAppear {
            self.isVisible = true
            self.scheduleAutoLoad()
        }
        .task(id: self.autoLoadTrigger) { await self.autoLoadIfNeeded() }
        .onChange(of: self.isLoading) { _, isLoading in
            if !isLoading {
                self.scheduleAutoLoad()
            }
        }
        .onDisappear {
            self.isVisible = false
            self.attemptedTrigger = nil
            self.isAttempting = false
        }
    }

    private var canAutoLoad: Bool {
        self.autoLoad && self.isVisible && !self.isLoading && !self.isAttempting && self.attemptedTrigger != self.autoLoadTrigger
    }

    private func autoLoadIfNeeded() async {
        guard self.canAutoLoad else { return }
        self.attemptedTrigger = self.autoLoadTrigger
        self.isAttempting = true
        await self.action()
        self.isAttempting = false
        self.scheduleAutoLoad()
    }

    private func scheduleAutoLoad() {
        if self.canAutoLoad {
            Task { await self.autoLoadIfNeeded() }
        }
    }
}
