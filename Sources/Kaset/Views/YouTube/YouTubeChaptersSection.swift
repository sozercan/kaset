import SwiftUI

struct YouTubeChaptersSection: View {
    let chapters: [YouTubeChapter]
    let activeChapterID: () -> YouTubeChapter.ID?
    let canSeekToChapter: (YouTubeChapter) -> Bool
    let seekToChapter: (YouTubeChapter) -> Void

    @State private var isExpanded: Bool

    init(
        chapters: [YouTubeChapter],
        activeChapterID: @escaping () -> YouTubeChapter.ID?,
        canSeekToChapter: @escaping (YouTubeChapter) -> Bool,
        seekToChapter: @escaping (YouTubeChapter) -> Void,
        initiallyExpanded: Bool = true
    ) {
        self.chapters = chapters
        self.activeChapterID = activeChapterID
        self.canSeekToChapter = canSeekToChapter
        self.seekToChapter = seekToChapter
        self._isExpanded = State(initialValue: initiallyExpanded)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            self.header

            if self.isExpanded {
                YouTubeChaptersShelf(
                    chapters: self.chapters,
                    activeChapterID: self.activeChapterID,
                    canSeekToChapter: self.canSeekToChapter,
                    seekToChapter: self.seekToChapter
                )
            }
        }
        .accessibilityIdentifier(AccessibilityID.YouTubeContent.chaptersSection)
    }

    private var header: some View {
        Button {
            self.isExpanded.toggle()
        } label: {
            HStack(spacing: 6) {
                Text("Chapters", comment: "Video chapters section header")
                    .font(.title3.bold())

                Image(systemName: self.isExpanded ? "chevron.down" : "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
        }
        .buttonStyle(.plain)
        .accessibilityValue(
            self.isExpanded ? String(localized: "Showing") : String(localized: "Hidden")
        )
    }
}

private struct YouTubeChaptersShelf: View {
    let chapters: [YouTubeChapter]
    let activeChapterID: () -> YouTubeChapter.ID?
    let canSeekToChapter: (YouTubeChapter) -> Bool
    let seekToChapter: (YouTubeChapter) -> Void

    var body: some View {
        let activeID = self.activeChapterID()
        CarouselShelf(
            accessibilityLabel: String(localized: "Video chapters"),
            pageFraction: 0.82,
            showsControls: true,
            controlVerticalAlignment: .center,
            contentInset: 0
        ) {
            LazyHStack(alignment: .top, spacing: 10) {
                ForEach(self.chapters) { chapter in
                    Button {
                        self.seekToChapter(chapter)
                    } label: {
                        YouTubeChapterCard(chapter: chapter, isActive: chapter.id == activeID)
                    }
                    .buttonStyle(.interactiveRow)
                    .accessibilityLabel(
                        String(localized: "Jump to chapter: \(chapter.title)")
                    )
                    .disabled(!self.canSeekToChapter(chapter))
                }
            }
            .padding(.vertical, 2)
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}
