import AppKit
import SwiftUI

struct HomeItemCard {
    let item: HomeSectionItem
    let rank: Int?
    let allowsLikeActions: Bool
    let playlistPlayAction: (() -> Void)?
    let environment: EnvironmentValues
    let heading: NSColor?
    let caption: NSColor?

    init(
        item: HomeSectionItem,
        rank: Int?,
        allowsLikeActions: Bool,
        playlistPlayAction: (() -> Void)?,
        environment: EnvironmentValues
    ) {
        self.item = item
        self.rank = rank
        self.allowsLikeActions = allowsLikeActions
        self.playlistPlayAction = playlistPlayAction
        self.environment = environment
        self.heading = environment.deepColorTheme?.primary.nsColor
        self.caption = environment.deepColorTheme?.secondary.nsColor
    }

    nonisolated static func width(for item: HomeSectionItem) -> CGFloat {
        item.isVideoSong ? 284 : 160
    }

    var scale: MainWindowScale {
        self.environment.mainWindowScale
    }

    var width: CGFloat {
        self.scale.scaled(Self.width(for: self.item)).rounded()
    }

    var artworkHeight: CGFloat {
        self.scale.scaled(HomeItemCell.artworkHeight)
    }

    var artworkSize: CGSize {
        CGSize(width: self.width, height: self.artworkHeight)
    }

    var supportsLike: Bool {
        if case .song = self.item {
            self.allowsLikeActions
        } else {
            false
        }
    }

    var isExplicit: Bool {
        if case let .song(song) = self.item {
            song.isExplicit
        } else {
            false
        }
    }

    var isRightToLeft: Bool {
        self.environment.layoutDirection == .rightToLeft
    }

    var text: HomeItemCardArt.Text {
        HomeItemCardArt.Text(
            title: self.item.title,
            subtitle: self.item.homeCardSubtitle ?? "",
            isExplicit: self.isExplicit,
            width: self.width,
            windowScale: self.scale,
            isRightToLeft: self.isRightToLeft,
            heading: self.heading,
            caption: self.caption
        )
    }

    var accessibilityLabel: String {
        let base = self.rank.map { String(localized: "Number \($0), \(self.item.title)") } ?? self.item.title
        let parts = [base, self.item.homeCardSubtitle ?? "", self.isExplicit ? String(localized: "Explicit") : ""]
        return parts.filter { !$0.isEmpty }.joined(separator: ", ")
    }

    func hasSameContent(as other: Self) -> Bool {
        self.item.hasSameCardContent(as: other.item) && self.rank == other.rank
            && self.allowsLikeActions == other.allowsLikeActions && (self.playlistPlayAction == nil) == (other.playlistPlayAction == nil)
    }

    @MainActor
    func accessibilityActions(isLiked: Bool, toggleLike: @escaping () -> Void) -> [NSAccessibilityCustomAction] {
        var actions: [NSAccessibilityCustomAction] = []
        if let play = self.playlistPlayAction {
            actions.append(NSAccessibilityCustomAction(name: String(localized: "Play \(self.item.title)")) {
                play()
                return true
            })
        }
        if self.supportsLike {
            actions.append(NSAccessibilityCustomAction(name: isLiked ? String(localized: "Unlike") : String(localized: "Like")) {
                toggleLike()
                return true
            })
        }
        return actions
    }
}
