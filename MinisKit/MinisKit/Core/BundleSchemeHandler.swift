import Foundation
import WebKit
import UniformTypeIdentifiers

/// 自定义 URL scheme：lumo-bundle://
/// 用来绕过 file:// 无法 fetch 的限制（Pyodide / washm 都需要 fetch wasm）
@MainActor
final class BundleSchemeHandler: NSObject, WKURLSchemeHandler {

    /// 根目录（bundle 内某个子目录）
    private let rootDir: URL?
    private let scheme: String

    init(rootDir: URL?, scheme: String) {
        self.rootDir = rootDir
        self.scheme = scheme
        super.init()
    }

    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        guard let url = task.request.url,
              let root = rootDir else {
            task.didFailWithError(NSError(domain: "scheme", code: -1))
            return
        }

        // lumo-bundle://app/pyodide/pyodide.asm.wasm
        //   host = "app"，path = "/pyodide/pyodide.asm.wasm"
        var rel = url.path
        if rel.hasPrefix("/") { rel = String(rel.dropFirst()) }
        if rel.isEmpty { rel = "index.html" }

        let file = root.appendingPathComponent(rel)

        // 安全检查：不允许越权访问
        let rootPath = root.standardized.path
        let filePath = file.standardized.path
        guard filePath.hasPrefix(rootPath) else {
            task.didFailWithError(NSError(domain: "scheme", code: 403))
            return
        }

        guard let data = try? Data(contentsOf: file) else {
            let resp = HTTPURLResponse(url: url, statusCode: 404,
                                       httpVersion: "HTTP/1.1",
                                       headerFields: ["Content-Type": "text/plain"])
            if let r = resp {
                task.didReceive(r)
                task.didReceive(Data("404".utf8))
                task.didFinish()
            } else {
                task.didFailWithError(NSError(domain: "scheme", code: 404))
            }
            return
        }

        let mime = Self.mime(for: file.pathExtension)
        let headers: [String: String] = [
            "Content-Type": mime,
            "Content-Length": "\(data.count)",
            "Cache-Control": "no-store",
            // 关键：允许同源 fetch
            "Access-Control-Allow-Origin": "*"
        ]

        if let resp = HTTPURLResponse(url: url, statusCode: 200,
                                      httpVersion: "HTTP/1.1",
                                      headerFields: headers) {
            task.didReceive(resp)
            task.didReceive(data)
            task.didFinish()
        } else {
            task.didFailWithError(NSError(domain: "scheme", code: 500))
        }
    }

    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {
        // 无需处理
    }

    // MARK: MIME

    static func mime(for ext: String) -> String {
        switch ext.lowercased() {
        case "html", "htm": return "text/html; charset=utf-8"
        case "js", "mjs":   return "application/javascript; charset=utf-8"
        case "wasm":        return "application/wasm"
        case "json":        return "application/json; charset=utf-8"
        case "css":         return "text/css; charset=utf-8"
        case "zip":         return "application/zip"
        case "png":         return "image/png"
        case "jpg", "jpeg": return "image/jpeg"
        case "svg":         return "image/svg+xml"
        case "txt":         return "text/plain; charset=utf-8"
        default:            return "application/octet-stream"
        }
    }
}
