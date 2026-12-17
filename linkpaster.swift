import WebKit

final class QelthrixMenuBridge: NSObject, WKNavigationDelegate {
    func configure(_ webView: WKWebView) {
        webView.navigationDelegate = self
        webView.becomeFirstResponder()
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        webView.evaluateJavaScript("const el = document.getElementById('source-url'); el?.focus(); el?.click();")
    }
}
