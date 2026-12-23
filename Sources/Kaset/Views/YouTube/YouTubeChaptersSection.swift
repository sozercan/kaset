import SwiftUI

struct YouTubeChaptersSection: View {
    let chapters: [YouTubeChapter]
    let isActiveChapter: (YouTubeChapter) -> Bool
    let canSeek: Bool
    let seekToChapter: (YouTubeChapter) -> Void

    @State private var isExpanded: Bool

    init(
        chapters: [YouTubeChapter],
        isActiveChapter: @escaping (YouTubeChapter) -> Bool,
        canSeek: Bool,
        seekToChapter: @escaping (YouTubeChapter) -> Void,
        initiallyExpanded: Bool = true
    ) {
        self.chapters = chapters
        self.isActiveChapter = isActiveChapter
        self.canSeek = canSeek
        self.seekToChapter = seekToChapter
        self._isExpanded = State(initialValue: initiallyExpanded)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            self.header

            if self.isExpanded {
                self.shelf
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
                    .foregroundStyle(.artworkSecondary)
                    .accessibilityHidden(true)
            }
        }
        .buttonStyle(.plain)
        .accessibilityValue(
            self.isExpanded ? String(localized: "Showing") : String(localized: "Hidden")
        )
    }

    private var shelf: some View {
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
                        YouTubeChapterCard(chapter: chapter, isActive: self.isActiveChapter(chapter))
                    }
                    .buttonStyle(.interactiveRow)
                    .accessibilityLabel(
                        String(localized: "Jump to chapter: \(chapter.title)")
                    )
                    .disabled(!self.canSeek)
                }
            }
            .padding(.vertical, 2)
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}
