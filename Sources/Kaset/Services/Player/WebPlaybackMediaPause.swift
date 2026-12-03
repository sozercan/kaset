import WebKit

@MainActor
enum WebPlaybackMediaPause {
    static func tearDownPageMedia(in webView: WKWebView, cleanupScript: String) {
        webView.evaluateJavaScript(cleanupScript, completionHandler: nil)
        webView.pauseAllMediaPlayback(completionHandler: nil)
    }

    static func pauseSurvivingDocumentMedia(in webView: WKWebView, suppressionScript: String) {
        webView.evaluateJavaScript(suppressionScript, completionHandler: nil)
        webView.pauseAllMediaPlayback(completionHandler: nil)
    }
}
