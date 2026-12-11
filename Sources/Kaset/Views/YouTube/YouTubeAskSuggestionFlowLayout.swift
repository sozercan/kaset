import SwiftUI

struct YouTubeAskSuggestionFlowLayout: Layout {
    let horizontalSpacing: CGFloat
    let verticalSpacing: CGFloat

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache _: inout ()
    ) -> CGSize {
        let maximumWidth = proposal.width ?? .greatestFiniteMagnitude
        let measured = self.measure(subviews: subviews, maximumWidth: maximumWidth)
        return CGSize(
            width: proposal.width ?? measured.width,
            height: measured.height
        )
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal _: ProposedViewSize,
        subviews: Subviews,
        cache _: inout ()
    ) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(ProposedViewSize(
                width: bounds.width,
                height: nil
            ))
            if x > bounds.minX, x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + self.verticalSpacing
                rowHeight = 0
            }
            subview.place(
                at: CGPoint(x: x, y: y),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: size.width, height: size.height)
            )
            x += size.width + self.horizontalSpacing
            rowHeight = max(rowHeight, size.height)
        }
    }

    private func measure(
        subviews: Subviews,
        maximumWidth: CGFloat
    ) -> CGSize {
        var rowWidth: CGFloat = 0
        var rowHeight: CGFloat = 0
        var measuredWidth: CGFloat = 0
        var measuredHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(ProposedViewSize(
                width: maximumWidth,
                height: nil
            ))
            let proposedWidth = rowWidth == 0
                ? size.width
                : rowWidth + self.horizontalSpacing + size.width
            if rowWidth > 0, proposedWidth > maximumWidth {
                measuredWidth = max(measuredWidth, rowWidth)
                measuredHeight += rowHeight + self.verticalSpacing
                rowWidth = size.width
                rowHeight = size.height
            } else {
                rowWidth = proposedWidth
                rowHeight = max(rowHeight, size.height)
            }
        }

        measuredWidth = max(measuredWidth, rowWidth)
        measuredHeight += rowHeight
        return CGSize(width: measuredWidth, height: measuredHeight)
    }
}
