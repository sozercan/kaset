import SwiftUI

struct CarouselShelf<Content: View>: View {
    let accessibilityLabel: String
    var pageFraction: CGFloat = 0.85
    var showsControls = true
    var controlVerticalAlignment = VerticalAlignment.center
    var contentInset: CGFloat = 0
    @ViewBuilder let content: () -> Content

    @State private var scrollPosition = ScrollPosition(edge: .leading)
    @State private var hover = CarouselShelfHover()
    @State private var metrics = CarouselShelfMetrics()
    @State private var overflow = CarouselShelfOverflow()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 0) {
                Spacer().frame(width: self.contentInset)
                self.content()
                Spacer().frame(width: self.contentInset)
            }
        }
        .scrollPosition(self.$scrollPosition)
        .onScrollGeometryChange(for: ScrollGeometry.self, of: { $0 }, action: { _, geometry in
            self.metrics.update(geometry)
            let overflow = CarouselShelfOverflow(leading: self.metrics.offset > 1, trailing: self.metrics.maxOffset - self.metrics.offset > 1)
            if overflow != self.overflow {
                self.overflow = overflow
            }
        })
        .modifier(CarouselShelfPagingControls(
            accessibilityLabel: self.accessibilityLabel,
            showsLeading: self.showsControls && self.overflow.leading,
            showsTrailing: self.showsControls && self.overflow.trailing,
            controlVerticalAlignment: self.controlVerticalAlignment,
            contentInset: self.contentInset,
            page: self.page(_:),
            hover: self.hover
        ))
        .onHover { self.hover.isHovering = $0 }
    }

    private func page(_ direction: CarouselShelfDirection) {
        let step = max(1, self.metrics.viewport * self.pageFraction) * (direction == .leading ? -1 : 1)
        let destination = min(max(self.metrics.offset + step, 0), self.metrics.maxOffset)
        withAnimation(self.reduceMotion ? nil : AppAnimation.smooth) {
            self.scrollPosition.scrollTo(x: destination)
        }
    }
}

struct CarouselShelfSection<Items: RandomAccessCollection, Header: View, ItemContent: View>: View where Items.Element: Identifiable {
    let accessibilityLabel: String
    let items: Items
    var itemAlignment = VerticalAlignment.center
    var showsControls = true
    var contentInset: CGFloat = 0
    @ViewBuilder let header: () -> Header
    @ViewBuilder let itemContent: (Items.Element) -> ItemContent

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            self.header()
                .padding(.horizontal, self.contentInset)
            CarouselShelf(accessibilityLabel: self.accessibilityLabel, showsControls: self.showsControls, contentInset: self.contentInset) {
                LazyHStack(alignment: self.itemAlignment, spacing: 16) {
                    ForEach(self.items) { self.itemContent($0) }
                }
            }
        }
    }
}

struct CarouselShelfPagingControls: ViewModifier {
    let accessibilityLabel: String
    let showsLeading: Bool
    let showsTrailing: Bool
    let controlVerticalAlignment: VerticalAlignment
    let contentInset: CGFloat
    let page: (CarouselShelfDirection) -> Void
    let hover: CarouselShelfHover

    @FocusState private var focusedDirection: CarouselShelfDirection?
    @Environment(\.layoutDirection) private var layoutDirection

    static var accessibilityHint: String {
        String(localized: "Scrolls this shelf by one page")
    }

    static func accessibilityLabel(shelf: String, isLeft: Bool) -> String {
        isLeft ? String(localized: "Scroll \(shelf) left") : String(localized: "Scroll \(shelf) right")
    }

    func body(content: Content) -> some View {
        content
            .overlay(alignment: Alignment(horizontal: .leading, vertical: self.controlVerticalAlignment)) {
                self.control(.leading, isShown: self.showsLeading)
            }
            .overlay(alignment: Alignment(horizontal: .trailing, vertical: self.controlVerticalAlignment)) {
                self.control(.trailing, isShown: self.showsTrailing)
            }
            .animation(AppAnimation.quick, value: self.showsLeading)
            .animation(AppAnimation.quick, value: self.showsTrailing)
            .animation(AppAnimation.quick, value: self.isProminent)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(self.accessibilityLabel)
    }

    private var isProminent: Bool {
        self.hover.isHovering || self.focusedDirection != nil
    }

    @ViewBuilder
    private func control(_ direction: CarouselShelfDirection, isShown: Bool) -> some View {
        if isShown {
            let isLeft = direction.isLeft(in: self.layoutDirection)
            Button {
                self.page(direction)
            } label: {
                Image(systemName: isLeft ? "chevron.left" : "chevron.right")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.primary)
                    .frame(width: 38, height: 38)
                    .contentShape(.circle)
            }
            .buttonStyle(.plain)
            .focused(self.$focusedDirection, equals: direction)
            .compatGlass(interactive: true, in: .circle)
            .opacity(self.isProminent ? 1 : 0.72)
            .scaleEffect(self.focusedDirection == direction ? 1.04 : 1)
            .shadow(color: .black.opacity(self.isProminent ? 0.18 : 0.10), radius: self.isProminent ? 10 : 8, x: 0, y: self.isProminent ? 4 : 3)
            .accessibilityLabel(Self.accessibilityLabel(shelf: self.accessibilityLabel, isLeft: isLeft))
            .accessibilityHint(Self.accessibilityHint)
            .padding(direction == .leading ? .leading : .trailing, self.contentInset + 4)
            .transition(.opacity.combined(with: .scale(scale: 0.9)))
        }
    }
}

@MainActor
@Observable
final class CarouselShelfHover {
    var isHovering = false
}

@MainActor
private final class CarouselShelfMetrics {
    var offset: CGFloat = 0
    var viewport: CGFloat = 0
    var maxOffset: CGFloat = 0

    func update(_ geometry: ScrollGeometry) {
        self.viewport = max(0, geometry.containerSize.width)
        self.maxOffset = max(0, geometry.contentSize.width - self.viewport)
        self.offset = min(max(geometry.contentOffset.x, 0), self.maxOffset)
    }
}

private struct CarouselShelfOverflow: Equatable {
    var leading = false
    var trailing = false
}

enum CarouselShelfDirection: Hashable {
    case leading
    case trailing

    init(isLeft: Bool, in layoutDirection: LayoutDirection) {
        self = isLeft == (layoutDirection == .leftToRight) ? .leading : .trailing
    }

    func isLeft(in layoutDirection: LayoutDirection) -> Bool {
        (self == .leading) == (layoutDirection == .leftToRight)
    }
}
