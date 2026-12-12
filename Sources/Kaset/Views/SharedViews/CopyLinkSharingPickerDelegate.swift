import AppKit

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
