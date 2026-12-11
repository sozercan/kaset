import SwiftUI

struct SkeletonView: View {
    let cornerRadius: CGFloat

    static func rectangle(cornerRadius: CGFloat = 8) -> SkeletonView {
        SkeletonView(cornerRadius: cornerRadius)
    }

    var body: some View {
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            self.shape(Color.primary.opacity(0.1))
        } else {
            TimelineView(.animation) { timeline in
                let progress = timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.5) / 1.5
                self.shape(LinearGradient(
                    colors: [.primary.opacity(0.08), .primary.opacity(0.18), .primary.opacity(0.08)],
                    startPoint: UnitPoint(x: progress * 3 - 1, y: 0),
                    endPoint: UnitPoint(x: progress * 3, y: 0)
                ))
            }
        }
    }

    private func shape(_ fill: some ShapeStyle) -> some View {
        RoundedRectangle(cornerRadius: self.cornerRadius)
            .fill(.quaternary)
            .overlay(RoundedRectangle(cornerRadius: self.cornerRadius).fill(fill))
    }
}

struct SkeletonShelvesView: View {
    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 32) {
                ForEach(0 ..< 4, id: \.self) { index in
                    self.shelf.fadeIn(delay: Double(index) * 0.1)
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 20)
        }
    }

    private var shelf: some View {
        VStack(alignment: .leading, spacing: 12) {
            SkeletonView.rectangle(cornerRadius: 4).frame(width: 150, height: 20)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 16) {
                    ForEach(0 ..< 5, id: \.self) { _ in
                        VStack(alignment: .leading, spacing: 8) {
                            SkeletonView.rectangle().frame(width: 160, height: 160)
                            SkeletonView.rectangle(cornerRadius: 4).frame(width: 128, height: 14)
                            SkeletonView.rectangle(cornerRadius: 4).frame(width: 80, height: 12)
                        }
                    }
                }
            }
        }
    }
}
