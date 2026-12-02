import SwiftUI
import WebKit

/// WKWebView 包装，可加载远程 URL 或沙盒内本地文件（用于预览 AI 生成的网站）
struct WebView: UIViewRepresentable {
    enum Source: Equatable {
        case url(URL)
        case file(URL)
        case html(String)
    }

    var source: Source
    @Binding var loading: Bool
    var onLoad: ((String) -> Void)? = nil

    func makeCoordinator() -> Coord { Coord(self) }

    func makeUIView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.allowsInlineMediaPlayback = true
        cfg.preferences.javaScriptCanOpenWindowsAutomatically = true

        let wv = WKWebView(frame: .zero, configuration: cfg)
        wv.navigationDelegate = context.coordinator
        wv.allowsBackForwardNavigationGestures = true
        load(wv)
        return wv
    }

    func updateUIView(_ wv: WKWebView, context: Context) {
        let c = context.coordinator
        if c.lastSource != source {
            c.lastSource = source
            load(wv)
        }
    }

    private func load(_ wv: WKWebView) {
        switch source {
        case .url(let u):
            wv.load(URLRequest(url: u))
        case .file(let u):
            wv.loadFileURL(u, allowingReadAccessTo: u.deletingLastPathComponent())
        case .html(let h):
            wv.loadHTMLString(h, baseURL: ToolRunnerWorkRoot.url)
        }
    }

    final class Coord: NSObject, WKNavigationDelegate {
        var lastSource: Source?
        let parent: WebView
        init(_ p: WebView) { parent = p; lastSource = p.source }

        func webView(_ wv: WKWebView, didStartProvisionalNavigation n: WKNavigation!) {
            DispatchQueue.main.async { self.parent.loading = true }
        }
        func webView(_ wv: WKWebView, didFinish n: WKNavigation!) {
            DispatchQueue.main.async {
                self.parent.loading = false
                self.parent.onLoad?(wv.url?.absoluteString ?? "")
            }
        }
        func webView(_ wv: WKWebView, didFail n: WKNavigation!, withError e: Error) {
            DispatchQueue.main.async { self.parent.loading = false }
        }
        func webView(_ wv: WKWebView, didFailProvisionalNavigation n: WKNavigation!,
                     withError e: Error) {
            DispatchQueue.main.async { self.parent.loading = false }
        }
    }
}
