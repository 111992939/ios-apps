import SwiftUI

/// 把任意文本文件渲染成可预览的页面
enum PreviewKit {

    static func source(for path: String, text: String) -> WebView.Source {
        let ext = (path as NSString).pathExtension.lowercased()
        switch ext {
        case "html", "htm":
            return .html(text)
        case "md", "markdown":
            return .html(page(markdown(text)))
        case "json":
            let pretty = formatJSON(text) ?? text
            return .html(page(code(pretty, lang: "json")))
        case "css", "js", "ts", "swift", "py", "sh", "yml", "yaml", "xml":
            return .html(page(code(text, lang: ext)))
        default:
            return .html(page("<pre>\(escape(text))</pre>"))
        }
    }

    // MARK: 外壳

    static func page(_ body: String) -> String {
        """
        <!DOCTYPE html><html><head><meta charset="utf-8">
        <meta name="viewport" content="width=device-width,initial-scale=1">
        <style>
        :root{color-scheme:light dark}
        body{font:16px/1.65 -apple-system,BlinkMacSystemFont,"SF Pro Text",sans-serif;
             margin:0;padding:18px 16px 40px;max-width:100%;overflow-wrap:break-word}
        h1{font-size:26px;line-height:1.25;margin:.8em 0 .5em;font-weight:700}
        h2{font-size:21px;margin:1.4em 0 .5em;font-weight:650}
        h3{font-size:18px;margin:1.2em 0 .4em;font-weight:600}
        p{margin:.7em 0}
        ul,ol{padding-left:1.4em;margin:.6em 0}
        li{margin:.25em 0}
        code{font-family:ui-monospace,"SF Mono",Menlo,monospace;font-size:.88em;
             background:rgba(127,127,127,.16);padding:.15em .38em;border-radius:5px}
        pre{background:rgba(127,127,127,.10);padding:12px;border-radius:10px;
            overflow-x:auto;margin:.9em 0}
        pre code{background:none;padding:0;font-size:12.5px;line-height:1.5}
        blockquote{margin:.8em 0;padding:.2em 0 .2em 12px;
                   border-left:3px solid rgba(127,127,127,.4);color:#8a8a8e}
        a{color:#7c3aed;text-decoration:none}
        hr{border:none;border-top:1px solid rgba(127,127,127,.3);margin:1.6em 0}
        table{border-collapse:collapse;width:100%;margin:.8em 0;font-size:14px}
        th,td{border:1px solid rgba(127,127,127,.3);padding:6px 9px;text-align:left}
        img{max-width:100%;border-radius:8px}
        </style></head><body>\(body)</body></html>
        """
    }

    // MARK: Markdown

    static func markdown(_ md: String) -> String {
        var lines = md.components(separatedBy: "\n")
        var out: [String] = []
        var inCode = false
        var codeBuf: [String] = []
        var inList = false

        func closeList() {
            if inList { out.append("</ul>"); inList = false }
        }

        for raw in lines {
            let line = raw

            if line.hasPrefix("```") {
                if inCode {
                    out.append("<pre><code>" + escape(codeBuf.joined(separator: "\n"))
                                + "</code></pre>")
                    codeBuf.removeAll()
                    inCode = false
                } else {
                    closeList()
                    inCode = true
                }
                continue
            }
            if inCode { codeBuf.append(line); continue }

            let t = line.trimmingCharacters(in: .whitespaces)

            if t.isEmpty {
                closeList()
                continue
            }
            if t.hasPrefix("### ") {
                closeList(); out.append("<h3>\(inline(String(t.dropFirst(4))))</h3>")
            } else if t.hasPrefix("## ") {
                closeList(); out.append("<h2>\(inline(String(t.dropFirst(3))))</h2>")
            } else if t.hasPrefix("# ") {
                closeList(); out.append("<h1>\(inline(String(t.dropFirst(2))))</h1>")
            } else if t.hasPrefix("- ") || t.hasPrefix("* ") {
                if !inList { out.append("<ul>"); inList = true }
                out.append("<li>\(inline(String(t.dropFirst(2))))</li>")
            } else if t == "---" || t == "***" {
                closeList(); out.append("<hr>")
            } else if t.hasPrefix("> ") {
                closeList()
                out.append("<blockquote>\(inline(String(t.dropFirst(2))))</blockquote>")
            } else {
                closeList()
                out.append("<p>\(inline(t))</p>")
            }
        }
        if inCode {
            out.append("<pre><code>" + escape(codeBuf.joined(separator: "\n")) + "</code></pre>")
        }
        closeList()
        lines = []
        return out.joined(separator: "\n")
    }

    /// 行内：粗体、行内代码、链接
    static func inline(_ s: String) -> String {
        var x = escape(s)
        x = x.replacingOccurrences(
            of: "`([^`]+)`", with: "<code>$1</code>", options: .regularExpression)
        x = x.replacingOccurrences(
            of: "\\*\\*([^*]+)\\*\\*", with: "<strong>$1</strong>",
            options: .regularExpression)
        x = x.replacingOccurrences(
            of: "\\[([^\\]]+)\\]\\(([^)]+)\\)",
            with: "<a href=\"$2\">$1</a>", options: .regularExpression)
        return x
    }

    // MARK: 代码

    static func code(_ text: String, lang: String) -> String {
        "<pre><code>\(escape(text))</code></pre>"
    }

    static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    // MARK: JSON 格式化

    static func formatJSON(_ s: String) -> String? {
        guard let d = s.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: d) else { return nil }
        guard let out = try? JSONSerialization.data(
            withJSONObject: obj,
            options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        else { return nil }
        return String(data: out, encoding: .utf8)
    }

    /// 压缩 JSON
    static func minifyJSON(_ s: String) -> String? {
        guard let d = s.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: d) else { return nil }
        guard let out = try? JSONSerialization.data(
            withJSONObject: obj,
            options: [.withoutEscapingSlashes]) else { return nil }
        return String(data: out, encoding: .utf8)
    }
}
