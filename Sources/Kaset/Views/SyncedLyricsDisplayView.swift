import SwiftUI

struct SyncedLyricsDisplayView: View {
    let lyrics: SyncedLyrics
    let currentLineIndex: Int?
    let displayTimeMs: Int?
    let onSeek: (Int) -> Void

    @State private var currentLineId: UUID?

    private var effectiveDisplayTimeMs: Int {
        self.displayTimeMs ?? -1
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 26) {
                    Spacer().frame(height: 140)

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

                    Spacer().frame(height: 180)
                }
                .padding(.horizontal, 32)
            }
            .scrollIndicators(.hidden)
            .mask(self.appleMusicFadeMask)
            .onChange(of: self.currentLineIndex, initial: true) { _, newLineIndex in
                guard let newLineIndex,
                      self.lyrics.lines.indices.contains(newLineIndex)
                else { return }

                let newId = self.lyrics.lines[newLineIndex].id
                guard newId != self.currentLineId else { return }

                self.currentLineId = newId
                withAnimation(.spring(response: 0.65, dampingFraction: 0.85)) {
                    proxy.scrollTo(newId, anchor: .center)
                }
            }
        }
    }

    private var appleMusicFadeMask: some View {
        LinearGradient(
            stops: [
                .init(color: .clear, location: 0.0),
                .init(color: .black, location: 0.12),
                .init(color: .black, location: 0.84),
                .init(color: .clear, location: 1.0),
            ],
            startPoint: .top,
            endPoint: .bottom
        )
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

    @State private var isHovered = false
    private let animation = Animation.spring(response: 0.42, dampingFraction: 0.82)

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(self.line.text.isEmpty ? "♪" : self.line.text)
                .font(.system(
                    size: self.status == .current ? 32 : 25,
                    weight: self.status == .current ? .bold : .semibold,
                    design: .default
                ))
                .foregroundStyle(.primary)

            if SettingsManager.shared.romanizationEnabled, let romaji = Romanizer.romanize(self.line.text) {
                Text(romaji)
                    .font(.system(size: self.status == .current ? 19 : 15, weight: .medium, design: .default))
                    .foregroundStyle(.secondary)
                    .opacity(self.status == .current ? 0.85 : 0.6)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .opacity(self.targetOpacity)
        .scaleEffect(self.status == .current ? 1.02 : 1.0, anchor: .leading)
        .blur(radius: self.status == .current || self.isHovered ? 0 : 0.6)
        .shadow(color: self.status == .current ? .white.opacity(0.22) : .clear, radius: 10)
        .animation(self.animation, value: self.status)
        .animation(AppAnimation.quick, value: self.isHovered)
        .multilineTextAlignment(.leading)
        .lineLimit(nil)
        .contentShape(.rect)
        .onHover { hovering in
            self.isHovered = hovering
        }
        .onTapGesture {
            self.onTap()
        }
        .padding(.vertical, 2)
    }

    private var targetOpacity: Double {
        if self.status == .current {
            return 1.0
        }
        if self.isHovered {
            return 0.72
        }
        return self.status == .previous ? 0.24 : 0.36
    }
}
