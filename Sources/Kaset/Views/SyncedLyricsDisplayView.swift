import SwiftUI

struct SyncedLyricsDisplayView: View {
    let lyrics: SyncedLyrics
    let currentLineIndex: Int?
    let displayTimeMs: Int?
    let onSeek: (Int) -> Void

    @State private var currentLineId: UUID?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var effectiveDisplayTimeMs: Int {
        self.displayTimeMs ?? -1
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .center, spacing: 20) {
                    Spacer().frame(height: 150)

                    ForEach(self.lyrics.lines.indices, id: \.self) { lineIndex in
                        let line = self.lyrics.lines[lineIndex]
                        let status = self.currentStatus(for: line, at: lineIndex)
                        SyncedLineView(
                            line: line,
                            status: status,
                            onTap: { self.onSeek(line.timeInMs) }
                        )
                        .id(line.id)
                    }

                    Spacer().frame(height: 150)
                }
                .padding(.horizontal, 24)
            }
            .scrollIndicators(.hidden)
            .onChange(of: self.currentLineIndex, initial: true) { _, newLineIndex in
                guard let newLineIndex,
                      self.lyrics.lines.indices.contains(newLineIndex)
                else { return }

                let newId = self.lyrics.lines[newLineIndex].id
                guard newId != self.currentLineId else { return }

                self.currentLineId = newId
                withAnimation(self.reduceMotion ? nil : .spring(response: 0.8, dampingFraction: 0.8)) {
                    proxy.scrollTo(newId, anchor: .center)
                }
            }
        }
    }

    private func currentStatus(for line: SyncedLyricLine, at lineIndex: Int) -> SyncedLyrics.LineStatus {
        if let currentLineIndex, self.lyrics.lines.indices.contains(currentLineIndex) {
            if lineIndex < currentLineIndex {
                return .previous
            }
            if lineIndex > currentLineIndex {
                return .upcoming
            }
            return .current
        }

        return line.timeInMs <= self.effectiveDisplayTimeMs ? .previous : .upcoming
    }
}

struct SyncedLineView: View {
    let line: SyncedLyricLine
    let status: SyncedLyrics.LineStatus
    let onTap: () -> Void

    private let animation = Animation.spring(response: 0.4, dampingFraction: 0.8)

    var body: some View {
        VStack(spacing: 4) {
            Text(self.line.text.isEmpty ? "♪" : self.line.text)
                .font(.system(size: self.status == .current ? 26 : 20, weight: self.status == .current ? .bold : .medium, design: .default))
                .foregroundStyle(self.status == .current ? .artworkPrimary : (self.status == .previous ? .artworkSecondary : .artworkTertiary))

            if SettingsManager.shared.romanizationEnabled, let romaji = Romanizer.romanize(self.line.text) {
                Text(romaji)
                    .font(.system(size: self.status == .current ? 18 : 14, weight: .regular, design: .default))
                    .italic()
                    .foregroundStyle(self.status == .current ? .artworkSecondary : .artworkTertiary)
                    .opacity(self.status == .current ? 0.8 : 0.5)
            }
        }
        .opacity(self.status == .current ? 1.0 : (self.status == .previous ? 0.6 : 0.4))
        .scaleEffect(self.status == .current ? 1.05 : 1.0)
        .blur(radius: self.status == .current ? 0 : 0.5)
        .animation(self.animation, value: self.status)
        .multilineTextAlignment(.center)
        .lineLimit(nil)
        .contentShape(Rectangle())
        .onTapGesture {
            self.onTap()
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(self.status == .current ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction(.default, self.onTap)
        .padding(.vertical, 4)
    }
}
