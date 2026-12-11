import AppKit
import SwiftUI

@MainActor
enum ShareContextMenu {
    private static let pickerDelegate = CopyLinkSharingPickerDelegate()

    static func showSharePicker(for url: URL) {
        let picker = NSSharingServicePicker(items: [url])
        picker.delegate = Self.pickerDelegate
        let mouseLocation = NSEvent.mouseLocation
        let window = NSApp.windows.first { $0.isVisible && $0.frame.contains(mouseLocation) } ?? NSApp.keyWindow
        guard let window, let contentView = window.contentView else { return }
        let windowPoint = window.convertPoint(fromScreen: mouseLocation)
        let targetView = contentView.hitTest(windowPoint) ?? contentView
        let rect = NSRect(origin: targetView.convert(windowPoint, from: nil), size: CGSize(width: 1, height: 1))
        picker.show(relativeTo: rect, of: targetView, preferredEdge: .minY)
    }

    @ViewBuilder
    static func menuItem(for item: ContextMenuItem) -> some View {
        if let url = item.shareURL {
            Button {
                Self.showSharePicker(for: url)
            } label: {
                Label(String(localized: "Share"), systemImage: "square.and.arrow.up")
            }
        }
    }
}

final class CopyLinkSharingPickerDelegate: NSObject, NSSharingServicePickerDelegate {
    func sharingServicePicker(
        _: NSSharingServicePicker,
        sharingServicesForItems items: [Any],
        proposedSharingServices proposedServices: [NSSharingService]
    ) -> [NSSharingService] {
        let title = String(localized: "Copy Link")
        guard let url = items.lazy.compactMap({ $0 as? URL }).first,
              !proposedServices.contains(where: { $0.title.localizedCaseInsensitiveCompare(title) == .orderedSame })
        else { return proposedServices }

        let copyLink = NSSharingService(
            title: title,
            image: NSImage(systemSymbolName: "link", accessibilityDescription: title) ?? NSImage(),
            alternateImage: nil
        ) {
            Self.copy(url, to: .general)
        }
        return [copyLink] + proposedServices
    }

    static func copy(_ url: URL, to pasteboard: NSPasteboard) {
        let link = url.absoluteString
        pasteboard.clearContents()
        pasteboard.setString(link, forType: .string)
        pasteboard.setString(link, forType: .URL)
    }
}
