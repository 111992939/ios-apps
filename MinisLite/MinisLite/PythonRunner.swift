import Foundation
import WebKit
import UIKit

/// Python 运行时：CPython 编译成 wasm（Pyodide），跑在 WKWebView 里。
/// 首次使用按需下载，不占安装包体积。支持纯 Python + 标准库，
/// 需要第三方包时用 micropip.install()。
@MainActor
final class PythonRunner: NSObject, ObservableObject {
    static let shared = PythonRunner()

    enum State: Equatable {
        case idle, loading, ready, failed(String)

        var text: String {
            switch self {
            case .idle:    return "未启动"
            case .loading: return "正在加载 CPython…"
            case .ready:   return "就绪"
            case .failed(let s): return "失败: \(s)"
            }
        }
    }

    @Published var state: State = .idle

    private var web: WKWebView?
    private var seq = 0
    private var waits: [Int: CheckedContinuation<String, Never>] = [:]
    private var bootWaiters: [CheckedContinuation<Bool, Never>] = []

    private let cdn = "https://cdn.jsdelivr.net/pyodide/v0.26.4/full"

    // MARK: 启动

    func ensure() async -> Bool {
        if case .ready = state { return true }
        if case .loading = state {
            return await withCheckedContinuation { c in bootWaiters.append(c) }
        }

        state = .loading
        let cfg = WKWebViewConfiguration()
        cfg.allowsInlineMediaPlayback = true
        let handler = WeakHandler(self)
        cfg.userContentController.add(handler, name: "py")

        let w = WKWebView(frame: CGRect(x: 0, y: 0, width: 1, height: 1),
                          configuration: cfg)
        w.isHidden = true
        web = w
        attachToWindow(w)
        w.loadHTMLString(html, baseURL: nil)

        return await withCheckedContinuation { c in bootWaiters.append(c) }
    }

    private func attachToWindow(_ w: WKWebView) {
        let scenes = UIApplication.shared.connectedScenes.compactMap {
            $0 as? UIWindowScene
        }
        guard let win = scenes.flatMap({ $0.windows }).first(where: { $0.isKeyWindow })
                ?? scenes.first?.windows.first,
              let vc = win.rootViewController else { return }
        w.alpha = 0.01
        w.frame = CGRect(x: -2, y: -2, width: 1, height: 1)
        vc.view.addSubview(w)
    }

    // MARK: 执行

    func run(_ code: String, timeout: Double = 90) async -> String {
        guard await ensure(), let w = web else {
            return "error: Python 运行时不可用（\(state.text)）"
        }
        seq += 1
        let id = seq
        let payload = jsonString(code)

        return await withCheckedContinuation { c in
            waits[id] = c
            let js = "runCode(\(id), \(payload));"
            w.evaluateJavaScript(js) { _, err in
                if let err = err {
                    if let cont = self.waits.removeValue(forKey: id) {
                        cont.resume(returning: "JS 错误: \(err.localizedDescription)")
                    }
                }
            }
            // 超时保护
            Task {
                try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
                if let cont = self.waits.removeValue(forKey: id) {
                    cont.resume(returning: "error: 执行超时 \(Int(timeout))s")
                }
            }
        }
    }

    // MARK: 消息回调

    fileprivate func onMessage(_ body: Any) {
        guard let d = body as? [String: Any],
              let type = d["type"] as? String else { return }

        switch type {
        case "ready":
            state = .ready
            flushBoot(true)

        case "error":
            let msg = d["text"] as? String ?? "unknown"
            state = .failed(msg)
            flushBoot(false)

        case "result":
            let id = d["id"] as? Int ?? -1
            let text = d["text"] as? String ?? ""
            if let cont = waits.removeValue(forKey: id) {
                cont.resume(returning: text)
            }

        case "log":
            break

        default:
            break
        }
    }

    private func flushBoot(_ ok: Bool) {
        let list = bootWaiters
        bootWaiters.removeAll()
        list.forEach { $0.resume(returning: ok) }
    }

    private func jsonString(_ s: String) -> String {
        let d = (try? JSONSerialization.data(withJSONObject: [s])) ?? Data()
        let a = String(data: d, encoding: .utf8) ?? "[\"\"]"
        return String(a.dropFirst().dropLast())
    }

    // MARK: 引导页

    private var html: String {
        """
        <!DOCTYPE html><html><head><meta charset="utf-8">
        <script src="\(cdn)/pyodide.js"></script>
        </head><body><script>
        let py = null;
        let buf = [];
        let curId = 0;

        function post(o){ window.webkit.messageHandlers.py.postMessage(o); }

        async function boot(){
          try {
            py = await loadPyodide({ indexURL: "\(cdn)/" });
            py.setStdout({ batched: s => buf.push(s) });
            py.setStderr({ batched: s => buf.push(s) });
            post({type:"ready"});
          } catch(e) { post({type:"error", text: String(e)}); }
        }
        boot();

        async function runCode(id, code){
          curId = id;
          buf = [];
          let ret = "";
          try {
            const r = await py.runPythonAsync(code);
            if (r !== undefined && r !== null) ret = String(r);
          } catch(e) {
            buf.push("Traceback:\\n" + String(e));
          }
          const out = buf.join("\\n");
          post({type:"result", id: id, text: (out ? out + "\\n" : "") + ret});
          return out;
        }
        </script></body></html>
        """
    }
}

/// 避免 WKUserContentController 强引用造成循环
private final class WeakHandler: NSObject, WKScriptMessageHandler {
    weak var target: PythonRunner?
    init(_ t: PythonRunner) { target = t }
    func userContentController(_ c: WKUserContentController,
                               didReceive message: WKScriptMessage) {
        Task { @MainActor in target?.onMessage(message.body) }
    }
}
