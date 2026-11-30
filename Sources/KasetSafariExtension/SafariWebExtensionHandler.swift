import AppKit
import SafariServices

@objc(SafariWebExtensionHandler)
final class SafariWebExtensionHandler: NSObject, NSExtensionRequestHandling {
    func beginRequest(with context: NSExtensionContext) {
        let item = context.inputItems.first as? NSExtensionItem
        let message = item?.userInfo?[SFExtensionMessageKey] as? [String: Any]

        guard let url = KasetLink.validated(message?["url"] as? String) else {
            Self.complete(context, ok: false)
            return
        }

        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        nonisolated(unsafe) let pendingContext = context
        NSWorkspace.shared.open(
            [url],
            withApplicationAt: Self.containingAppURL,
            configuration: configuration
        ) { _, error in
            Self.complete(pendingContext, ok: error == nil)
        }
    }

    private static var containingAppURL: URL {
        Bundle.main.bundleURL
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private static func complete(_ context: NSExtensionContext, ok: Bool) {
        let response = NSExtensionItem()
        response.userInfo = [SFExtensionMessageKey: ["ok": ok]]
        context.completeRequest(returningItems: [response])
    }
}

enum KasetLink {
    static func validated(_ string: String?) -> URL? {
        guard let string,
              let components = URLComponents(string: string),
              components.scheme == "kaset",
              components.host == "open",
              let url = components.url
        else { return nil }
        return url
    }
}
