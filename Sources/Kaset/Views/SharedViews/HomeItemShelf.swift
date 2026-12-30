import AppKit
import SwiftUI

struct HomeItemShelfActions {
    let activate: (HomeSectionItem) -> Void
    let playPlaylist: (HomeSectionItem) -> (() -> Void)?
    let contextMenu: ((HomeSectionItem) -> AnyView)?
}

struct HomeItemShelfSection: View {
    let section: HomeSection
    let contentInset: CGFloat
    let actions: HomeItemShelfActions

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(self.section.title)
                .windowFont(.title2)
                .fontWeight(.bold)
                .padding(.horizontal, self.contentInset)
            HomeItemShelf(section: self.section, contentInset: self.contentInset, actions: self.actions)
                .accessibilityElement(children: .contain)
                .accessibilityLabel(self.section.title)
        }
    }
}

private struct HomeItemShelf: NSViewRepresentable {
    let section: HomeSection
    let contentInset: CGFloat
    let actions: HomeItemShelfActions
    @Environment(\.self) private var environment

    func makeNSView(context _: Context) -> HomeItemShelfView {
        let view = HomeItemShelfView(contentInset: self.contentInset)
        self.configure(view)
        view.installObservers()
        return view
    }

    func updateNSView(_ view: HomeItemShelfView, context _: Context) {
        self.configure(view)
    }

    private func configure(_ view: HomeItemShelfView) {
        view.apply(HomeItemShelfView.Configuration(
            items: self.section.items,
            isChart: self.section.isChart,
            accessibilityLabel: self.section.title,
            actions: self.actions,
            environment: self.environment
        ))
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView _: HomeItemShelfView, context _: Context) -> CGSize? {
        CGSize(width: proposal.width ?? 0, height: self.environment.mainWindowScale.scaled(HomeItemCell.height))
    }

    static func dismantleNSView(_ view: HomeItemShelfView, coordinator _: ()) {
        view.removeObservers()
    }
}
