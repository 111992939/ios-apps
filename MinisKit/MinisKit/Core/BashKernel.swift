import SwiftUI
import WebKit

/// 真 bash 内核（washm WASM），跑在 WKWebView 里
@MainActor
final class BashKernel: NSObject, ObservableObject {
    static let shared = BashKernel()

    @Published var ready = false
    @Published var booting = true
    @Published var error: String?

    private var webView: WKWebView?
    private var pending: [String: CheckedContinuation<String, Never>] = [:]
    private var seq = 0

    func boot() {
        guard webView == nil else { return }
        let cfg = WKWebViewConfiguration()
        cfg.preferences.setValue(true, forKey: "allowFileAccessFromFileURLs")
        cfg.setValue(true, forKey: "allowUniversalAccessFromFileURLs")
        if let dir = Bundle.main.url(forResource: "washm", withExtension: nil) {
            let h = BundleSchemeHandler(rootDir: dir, scheme: "lumo-shell")
            cfg.setURLSchemeHandler(h, forURLScheme: "lumo-shell")
        }

        let handler = ScriptHandler { [weak self] body in
            Task { @MainActor in self?.handle(body) }
        }
        cfg.userContentController.add(handler, name: "shell")

        guard let dir = Bundle.main.url(forResource: "washm", withExtension: nil)
        else {
            error = "缺少 washm 资源"
            booting = false
            return
        }
        let wv = WKWebView(frame: .zero, configuration: cfg)
        wv.isHidden = true
        if let u = URL(string: "lumo-shell://app/index.html") {
            wv.load(URLRequest(url: u))
        }
        webView = wv

        // 最多等 20 秒
        Task {
            for _ in 0..<100 {
                try? await Task.sleep(nanoseconds: 200_000_000)
                if ready { return }
                if error != nil { return }
            }
            if !ready {
                error = "启动超时"
                booting = false
            }
        }
    }

    /// 执行一条 bash 命令
    func run(_ cmd: String) async -> String {
        if !ready {
            boot()
            // 等就绪
            for _ in 0..<80 {
                try? await Task.sleep(nanoseconds: 250_000_000)
                if ready { break }
            }
            if !ready {
                let detail = error.map { " (" + $0 + ")" } ?? ""
                return "error: shell 未就绪" + detail
            }
        }
        guard let wv = webView else { return "error: 无 webview" }

        let id = "c\(seq)"
        seq += 1
        // 不用 evaluateJavaScript 的返回值：run 是 async，返回 Promise 无法桥接
        let js = "void LumoShell.runForHost(\(jsonLiteral(cmd)), \(jsonLiteral(id)))"

        return await withCheckedContinuation { cont in
            pending[id] = cont
            wv.evaluateJavaScript(js) { _, err in
                guard let err else { return }
                Task { @MainActor in
                    if let c = self.pending.removeValue(forKey: id) {
                        c.resume(returning: "error: \(err.localizedDescription)")
                    }
                }
            }
        }
    }

    /// 把宿主文件写入内存文件系统
    func putFile(path: String, text: String) {
        webView?.evaluateJavaScript(
            "LumoShell.put(\(jsonLiteral(path)), \(jsonLiteral(text)))",
            completionHandler: nil)
    }

    func readFile(path: String) async -> String? {
        guard let wv = webView else { return nil }
        return await withCheckedContinuation { cont in
            wv.evaluateJavaScript("JSON.stringify(LumoShell.get(\(jsonLiteral(path))))") { r, _ in
                guard let s = r as? String, s != "null",
                      let d = s.data(using: .utf8),
                      let v = try? JSONDecoder().decode(String.self, from: d)
                else { cont.resume(returning: nil); return }
                cont.resume(returning: v)
            }
        }
    }

    private func handle(_ body: Any) {
        guard let d = body as? [String: Any],
              let type = d["type"] as? String else { return }

        if type == "ready" {
            ready = true
            booting = false
            error = nil
            return
        }

        if type == "done" {
            guard let id = d["id"] as? String else { return }
            let out = (d["out"] as? String) ?? ""
            if let c = pending.removeValue(forKey: id) {
                c.resume(returning: out)
            }
        }
    }

    private func jsonLiteral(_ s: String) -> String {
        let e = s
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: "\\n")
            .replacingOccurrences(of: "\r", with: "\\r")
            .replacingOccurrences(of: "\t", with: "\\t")
        return "\"\(e)\""
    }
}

private final class ScriptHandler: NSObject, WKScriptMessageHandler {
    let cb: (Any) -> Void
    init(_ cb: @escaping (Any) -> Void) { self.cb = cb }
    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) {
        cb(m.body)
    }
}
