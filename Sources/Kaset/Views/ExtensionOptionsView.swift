import SwiftUI
import WebKit

struct ExtensionOptionsView: NSViewRepresentable {
    let page: WebKitManager.ExtensionPage

    func makeNSView(context _: Context) -> WKWebView {
        let configuration = (self.page.configuration.copy() as? WKWebViewConfiguration) ?? self.page.configuration
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.load(URLRequest(url: self.page.url))
        return webView
    }

    func updateNSView(_ webView: WKWebView, context _: Context) {
        webView.isInspectable = true
    }
}
