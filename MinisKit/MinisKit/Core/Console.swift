import CryptoKit
import Foundation
import JavaScriptCore
import Combine

/// 内置控制台：轻量 shell。不是真 Linux，但支持常用命令 + JS 引擎。
@MainActor
final class Console: ObservableObject {
    static let shared = Console()

    @Published var lines: [ConsoleLine] = []
    @Published var cwd: String = "/"
    @Published var history: [String] = []
    /// 脚本变量
    var vars: [String: String] = [:]

    private let fm = FileManager.default
    private var root: URL { ToolRunnerWorkRoot.url }

    init() {
        append(.output, "MinisLite Console — 输入 help 查看命令")
    }

    // MARK: 输出

    func append(_ kind: ConsoleLine.Kind, _ text: String) {
        lines.append(ConsoleLine(kind: kind, text: text))
        if lines.count > 2000 { lines.removeFirst(500) }
    }

    func clear() { lines.removeAll() }

    // MARK: 路径

    private func path(_ p: String) -> URL {
        if p.hasPrefix("/") {
            let rel = p == "/" ? "" : String(p.dropFirst())
            return root.appendingPathComponent(rel).standardizedFileURL
        }
        if p == "." { return path(cwd) }
        if p == ".." {
            var parts = cwd.split(separator: "/").map(String.init)
            if !parts.isEmpty { parts.removeLast() }
            return path("/" + parts.joined(separator: "/"))
        }
        let base = cwd.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return root.appendingPathComponent(base).appendingPathComponent(p)
            .standardizedFileURL
    }

    private func rel(_ u: URL) -> String {
        let r = u.standardizedFileURL.path
        let b = root.standardizedFileURL.path
        guard r.hasPrefix(b) else { return r }
        let s = String(r.dropFirst(b.count))
        return s.isEmpty ? "/" : s
    }

    // MARK: 执行

    func exec(_ line: String, _ depth: Int = 0) async -> String {
        let raw = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return "" }
        if depth == 0, history.last != raw { history.append(raw) }

        // 变量替换
        let trimmed = substituteVars(raw)

        // 输出重定向 > / >>
        if let (lhs, file, append) = parseRedirect(trimmed) {
            let out = await exec(lhs, depth + 1)
            let u = path(file)
            try? FileManager.default.createDirectory(
                at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
            if append, let old = try? String(contentsOf: u, encoding: .utf8) {
                try? (old + out + "\n").write(to: u, atomically: true, encoding: .utf8)
            } else {
                try? (out + "\n").write(to: u, atomically: true, encoding: .utf8)
            }
            return ""
        }

        // 管道
        if let chain = parsePipe(trimmed), chain.count >= 2 {
            var data = await exec(chain[0], depth + 1)
            for c in chain.dropFirst() {
                data = await pipeThrough(c, data)
            }
            return data
        }

        let parts = tokenize(trimmed)
        guard let cmd = parts.first else { return "" }
        let args = Array(parts.dropFirst())

        switch cmd {
        case "help":
            return """
            —— 文件 ——
            ls  cd  pwd  cat  head  tail  wc  mkdir  rm  mv  cp  touch
            find  stat  du  df  tree  diff
            —— 文本 ——
            echo  grep  sed  sort  uniq  tr  base64  sha256sum  md5
            —— 脚本 ——
            sh <文件.sh>       执行批处理脚本（内置命令）
            js <代码>          JavaScriptCore
            python <代码>      CPython (Pyodide)
            python -f x.py     执行文件
            export K=V         设置变量，用 $K 引用
            cmd > f / >> f     重定向输出
            cmd1 | grep x       管道
            —— 网络 ——
            curl <url>
            —— 其他 ——
            env  date  which  clear  help
            """

        case "clear":
            clear(); return ""

        case "pwd":
            return cwd

        case "cd":
            let t = args.first ?? "/"
            let u = path(t)
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: u.path, isDirectory: &isDir), isDir.boolValue {
                cwd = rel(u)
                return ""
            }
            return "cd: 无此目录 \(t)"

        case "ls":
            let u = path(args.first ?? ".")
            guard let items = try? fm.contentsOfDirectory(
                at: u, includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey],
                options: [.skipsHiddenFiles]) else { return "ls: 无法访问" }
            if items.isEmpty { return "(空)" }
            return items.sorted { $0.lastPathComponent < $1.lastPathComponent }
                .map { i -> String in
                    let v = try? i.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey])
                    return (v?.isDirectory ?? false)
                        ? "\(i.lastPathComponent)/"
                        : "\(i.lastPathComponent)"
                }.joined(separator: "  ")

        case "cat":
            guard let f = args.first else { return "用法: cat <文件>" }
            let u = path(f)
            guard let s = try? String(contentsOf: u, encoding: .utf8) else {
                return "cat: 无法读取 \(f)"
            }
            return s.count > 40000 ? String(s.prefix(40000)) + "\n…(截断)" : s

        case "head", "tail":
            var n = 10
            var file: String?
            for a in args {
                if a.hasPrefix("-"), let v = Int(a.dropFirst()) { n = v }
                else { file = a }
            }
            guard let f = file else { return "用法: \(cmd) [-n] <文件>" }
            guard let s = try? String(contentsOf: path(f), encoding: .utf8) else {
                return "\(cmd): 无法读取 \(f)"
            }
            let arr = s.components(separatedBy: "\n")
            return (cmd == "head" ? Array(arr.prefix(n)) : Array(arr.suffix(n)))
                .joined(separator: "\n")

        case "wc":
            guard let f = args.first,
                  let s = try? String(contentsOf: path(f), encoding: .utf8) else {
                return "wc: 无法读取"
            }
            let ls = s.components(separatedBy: "\n").count
            return "\(ls) 行  \(s.count) 字符  \(s.utf8.count) 字节  \(f)"

        case "mkdir":
            guard let d = args.first else { return "用法: mkdir <目录>" }
            do {
                try fm.createDirectory(at: path(d), withIntermediateDirectories: true)
                return ""
            } catch { return "mkdir: \(error.localizedDescription)" }

        case "touch":
            guard let f = args.first else { return "用法: touch <文件>" }
            return ToolRunnerWrite.shared.touch(f)

        case "rm":
            guard let f = args.first else { return "用法: rm <文件>" }
            do {
                try fm.removeItem(at: path(f)); return ""
            } catch { return "rm: \(error.localizedDescription)" }

        case "mv", "cp":
            guard args.count >= 2 else { return "用法: \(cmd) <源> <目标>" }
            do {
                if cmd == "mv" {
                    try fm.moveItem(at: path(args[0]), to: path(args[1]))
                } else {
                    try fm.copyItem(at: path(args[0]), to: path(args[1]))
                }
                return ""
            } catch { return "\(cmd): \(error.localizedDescription)" }

        case "echo":
            return args.joined(separator: " ")

        case "grep":
            guard args.count >= 2 else { return "用法: grep <模式> <文件>" }
            guard let s = try? String(contentsOf: path(args[1]), encoding: .utf8) else {
                return "grep: 无法读取"
            }
            let hits = s.components(separatedBy: "\n")
                .filter { $0.localizedCaseInsensitiveContains(args[0]) }
            return hits.isEmpty ? "(无匹配)" : hits.joined(separator: "\n")

        case "find":
            let kw = args.first ?? ""
            var out: [String] = []
            if let en = fm.enumerator(at: root, includingPropertiesForKeys: nil) {
                for case let u as URL in en where u.lastPathComponent.contains(kw) {
                    out.append(rel(u))
                    if out.count > 200 { break }
                }
            }
            return out.isEmpty ? "(无匹配)" : out.joined(separator: "\n")

        case "python", "py", "python3":
            var code = ""
            var scriptFile: String?

            if let first = args.first {
                if first == "-f" || first == "--file" {
                    scriptFile = args.dropFirst().first
                } else if first.hasSuffix(".py") {
                    scriptFile = first
                } else if first.hasPrefix("-") {
                    return "usage: python <code> | python x.py | python -f x.py"
                } else {
                    code = args.joined(separator: " ")
                }
            }

            if let f = scriptFile {
                guard let content = try? String(contentsOf: path(f), encoding: .utf8) else {
                    return "python: 无法读取 \(f)（当前目录 \(cwd)）"
                }
                code = content
            }

            guard !code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return "usage: python <code> | python x.py | python -f x.py"
            }
            return await PythonRunner.shared.run(code)

        case "sed":
            // sed 's/a/b/' file
            guard args.count >= 2 else { return "用法: sed 's/旧/新/' <文件>" }
            let expr = args[0]
            guard let s = try? String(contentsOf: path(args[1]), encoding: .utf8) else {
                return "sed: 无法读取"
            }
            return applySed(expr, s)

        case "sort":
            guard let f = args.first,
                  let s = try? String(contentsOf: path(f), encoding: .utf8) else {
                return "用法: sort <文件>"
            }
            return s.components(separatedBy: "\n").sorted().joined(separator: "\n")

        case "uniq":
            guard args.count >= 1,
                  let s = try? String(contentsOf: path(args[0]), encoding: .utf8) else {
                return "uniq: 无法读取"
            }
            var out: [String] = []
            for l in s.components(separatedBy: "\n") where out.last != l { out.append(l) }
            return out.joined(separator: "\n")

        case "tr":
            guard args.count >= 3 else { return "用法: tr <源> <目标> <文件>" }
            guard let s = try? String(contentsOf: path(args[2]), encoding: .utf8) else {
                return "tr: 无法读取"
            }
            let src = Array(args[0]), dst = Array(args[1])
            var map: [Character: Character] = [:]
            for (i, c) in src.enumerated() where i < dst.count { map[c] = dst[i] }
            return String(s.map { map[$0] ?? $0 })

        case "base64":
            guard let f = args.last, let s = try? String(contentsOf: path(f), encoding: .utf8)
            else { return "base64: 无法读取" }
            if args.contains("-d") {
                let d = Data(base64Encoded: s.trimmingCharacters(in: .whitespacesAndNewlines))
                return d.flatMap { String(data: $0, encoding: .utf8) } ?? "(二进制或解码失败)"
            }
            return Data(s.utf8).base64EncodedString()

        case "sha256sum", "md5":
            guard let f = args.first, let d = try? Data(contentsOf: path(f)) else {
                return "\(cmd): 无法读取"
            }
            return hashHex(d, algo: cmd) + "  \(f)"

        case "tree":
            let u = path(args.first ?? ".")
            var out: [String] = []
            var visited = 0
            func walk(_ x: URL, _ prefix: String) {
                guard visited < 300,
                      let items = try? fm.contentsOfDirectory(
                        at: x, includingPropertiesForKeys: [.isDirectoryKey],
                        options: [.skipsHiddenFiles]) else { return }
                for (i, it) in items.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }).enumerated() {
                    visited += 1
                    if visited > 300 { return }
                    let last = i == items.count - 1
                    let isDir = (try? it.resourceValues(forKeys: [.isDirectoryKey]))?
                        .isDirectory ?? false
                    out.append(prefix + (last ? "└── " : "├── ") + it.lastPathComponent
                               + (isDir ? "/" : ""))
                    if isDir {
                        walk(it, prefix + (last ? "    " : "│   "))
                    }
                }
            }
            out.append(rel(u) + "/")
            walk(u, "")
            return out.joined(separator: "\n")

        case "diff":
            guard args.count >= 2,
                  let a = try? String(contentsOf: path(args[0]), encoding: .utf8),
                  let b = try? String(contentsOf: path(args[1]), encoding: .utf8)
            else { return "用法: diff <文件1> <文件2>" }
            let la = a.components(separatedBy: "\n"), lb = b.components(separatedBy: "\n")
            var out: [String] = []
            let n = max(la.count, lb.count)
            for i in 0..<n {
                let x = i < la.count ? la[i] : nil
                let y = i < lb.count ? lb[i] : nil
                if x == y { continue }
                if let x = x { out.append("- \(x)") }
                if let y = y { out.append("+ \(y)") }
                if out.count > 400 { out.append("…(截断)"); break }
            }
            return out.isEmpty ? "(无差异)" : out.joined(separator: "\n")

        case "stat", "du", "df", "which", "alias":
            return info(cmd, args)

        case "sh", "bash", "source", ".":
            guard let f = args.first else {
                return "用法: sh <脚本.sh>"
            }
            guard let src = try? String(contentsOf: path(f), encoding: .utf8) else {
                return "sh: 无法读取 \(f)"
            }
            if depth > 8 { return "error: 脚本嵌套过深" }
            var out: [String] = []

            for rawLine in src.components(separatedBy: .newlines) {
                var t = rawLine.trimmingCharacters(in: .whitespaces)

                if t.isEmpty || t.hasPrefix("#") { continue }

                // 变量赋值 NAME=value
                if let eq = t.firstIndex(of: "="),
                   !t[..<eq].contains(" "),
                   !t.hasPrefix("export ") {
                    let k = String(t[..<eq])
                    let v = String(t[t.index(after: eq)...])
                        .trimmingCharacters(in: .whitespaces)
                    vars[k] = v
                    continue
                }

                // 行尾注释
                if let hash = t.range(of: " #") {
                    t = String(t[..<hash.lowerBound])
                        .trimmingCharacters(in: .whitespaces)
                }
                if t.isEmpty { continue }

                // && 串联
                let parts = t.components(separatedBy: "&&")
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                    .filter { !$0.isEmpty }

                for part in parts {
                    let r = await exec(part, depth + 1)
                    if !r.isEmpty { out.append(r) }
                }
            }

            return out.isEmpty ? "(脚本执行完成，无输出)" : out.joined(separator: "\n")

        case "export", "set":
            let joined = args.joined(separator: " ")
            if let eq = joined.firstIndex(of: "=") {
                let k = String(joined[..<eq]).trimmingCharacters(in: .whitespaces)
                let v = String(joined[joined.index(after: eq)...])
                    .trimmingCharacters(in: .whitespaces)
                if !k.isEmpty { vars[k] = v }
                return ""
            }
            if args.isEmpty {
                return vars.isEmpty ? "(无变量)"
                    : vars.map { "\($0.key)=\($0.value)" }.sorted()
                        .joined(separator: "\n")
            }
            return vars[args[0]] ?? ""

        case "js":
            let code = args.joined(separator: " ")
            guard !code.isEmpty else { return "用法: js <代码>" }
            return await ToolRunner.shared.run(name: "js_eval",
                                              arguments: "{\"code\":\(jsonString(code))}")

        case "curl":
            guard let u = args.first(where: { !$0.hasPrefix("-") }) else {
                return "用法: curl <url>"
            }
            return await ToolRunner.shared.run(name: "http_request",
                                              arguments: "{\"url\":\(jsonString(u))}")

        case "env":
            return """
            cwd=\(cwd)
            root=\(rel(root))
            platform=iOS
            shell=minislite-builtin (JavaScriptCore)
            """

        case "date":
            let f = DateFormatter()
            f.dateFormat = "yyyy-MM-dd HH:mm:ss"
            return f.string(from: Date())

        default:
            return "\(cmd): 未知命令（help 查看支持列表）"
        }
    }

    // MARK: 分词

    private func tokenize(_ s: String) -> [String] {
        var out: [String] = []
        var cur = ""
        var quote: Character?
        for ch in s {
            if let q = quote {
                if ch == q { quote = nil } else { cur.append(ch) }
            } else if ch == "\"" || ch == "'" {
                quote = ch
            } else if ch == " " || ch == "\t" {
                if !cur.isEmpty { out.append(cur); cur = "" }
            } else {
                cur.append(ch)
            }
        }
        if !cur.isEmpty { out.append(cur) }
        return out
    }

    // MARK: 脚本辅助

    private func substituteVars(_ s: String) -> String {
        guard s.contains("$") else { return s }
        var r = s
        for (k, v) in vars.sorted(by: { $0.key.count > $1.key.count }) {
            r = r.replacingOccurrences(of: "${\(k)}", with: v)
            r = r.replacingOccurrences(of: "$\(k)", with: v)
        }
        return r
    }

    private func parseRedirect(_ s: String) -> (String, String, Bool)? {
        if let r = s.range(of: ">>") {
            let lhs = String(s[..<r.lowerBound]).trimmingCharacters(in: .whitespaces)
            let rhs = String(s[r.upperBound...]).trimmingCharacters(in: .whitespaces)
            if !lhs.isEmpty, !rhs.isEmpty { return (lhs, rhs, true) }
        }
        if let r = s.range(of: ">") {
            let lhs = String(s[..<r.lowerBound]).trimmingCharacters(in: .whitespaces)
            let rhs = String(s[r.upperBound...]).trimmingCharacters(in: .whitespaces)
            if !lhs.isEmpty, !rhs.isEmpty { return (lhs, rhs, false) }
        }
        return nil
    }

    private func parsePipe(_ s: String) -> [String]? {
        guard s.contains("|") else { return nil }
        let parts = s.split(separator: "|")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        return parts.count >= 2 ? parts : nil
    }

    private func pipeThrough(_ cmd: String, _ input: String) async -> String {
        let p = tokenize(cmd)
        guard let name = p.first else { return input }
        let a = Array(p.dropFirst())
        let lines = input.components(separatedBy: "\n")

        switch name {
        case "grep":
            guard let pat = a.first else { return input }
            let hit = lines.filter { $0.localizedCaseInsensitiveContains(pat) }
            return hit.isEmpty ? "(无匹配)" : hit.joined(separator: "\n")
        case "wc":
            return "\(lines.count) 行  \(input.count) 字符"
        case "head":
            return lines.prefix(Int(a.first ?? "10") ?? 10).joined(separator: "\n")
        case "tail":
            return lines.suffix(Int(a.first ?? "10") ?? 10).joined(separator: "\n")
        case "sort":
            return lines.sorted().joined(separator: "\n")
        case "uniq":
            var o: [String] = []
            for l in lines where o.last != l { o.append(l) }
            return o.joined(separator: "\n")
        case "cat":
            return input
        case "echo":
            let extra = a.joined(separator: " ")
            return extra.isEmpty ? input : (extra + "\n" + input)
        case "tee":
            return input
        default:
            return "error: 管道暂不支持 \(name)（可用 grep/wc/head/tail/sort/uniq/echo）"
        }
    }

    private func jsonString(_ s: String) -> String {
        let d = (try? JSONSerialization.data(withJSONObject: [s])) ?? Data()
        let arr = String(data: d, encoding: .utf8) ?? "[\"\"]"
        return String(arr.dropFirst().dropLast())
    }

    // MARK: 辅助

    private func hashHex(_ d: Data, algo: String) -> String {
        let b: [UInt8] = algo == "md5"
            ? Array(Insecure.MD5.hash(data: d))
            : Array(SHA256.hash(data: d))
        return b.map { String(format: "%02x", $0) }.joined()
    }

    /// 支持 s/旧/新/ 与 s/旧/新/g
    private func applySed(_ expr: String, _ text: String) -> String {
        guard expr.count > 3, expr.hasPrefix("s") else { return text }
        let body = expr.dropFirst(1)
        let sep = body.first ?? "/"
        let parts = body.dropFirst().split(separator: sep, omittingEmptySubsequences: false)
        guard parts.count >= 2 else { return text }
        let old = String(parts[0]), new = String(parts[1])
        let global = parts.count > 2 && parts[2].contains("g")
        guard !old.isEmpty else { return text }

        if global {
            return text.replacingOccurrences(of: old, with: new)
        }
        // 只替换每行第一处
        return text.components(separatedBy: "\n").map { line -> String in
            guard let r = line.range(of: old) else { return line }
            return line.replacingCharacters(in: r, with: new)
        }.joined(separator: "\n")
    }

    private func info(_ cmd: String, _ args: [String]) -> String {
        switch cmd {
        case "stat":
            guard let f = args.first else { return "用法: stat <文件>" }
            let u = path(f)
            guard let a = try? fm.attributesOfItem(atPath: u.path) else {
                return "stat: 无法访问 \(f)"
            }
            return """
            File: \(f)
            Size: \(a[.size] as? Int ?? 0)
            Type: \(a[.type] as? String ?? "?")
            Modified: \(a[.modificationDate] as? Date ?? Date())
            """

        case "du":
            let u = path(args.first ?? ".")
            var total = 0
            if let en = fm.enumerator(at: u, includingPropertiesForKeys: [.fileSizeKey]) {
                for case let f as URL in en {
                    total += (try? f.resourceValues(forKeys: [.fileSizeKey]))?
                        .fileSize ?? 0
                }
            }
            return "\(total) B\t\(args.first ?? ".")"

        case "df":
            let v = try? root.resourceValues(
                forKeys: [.volumeAvailableCapacityForImportantUsageKey,
                          .volumeTotalCapacityKey])
            let free = Double(v?.volumeAvailableCapacityForImportantUsage ?? 0) / 1_048_576
            let total = Double(v?.volumeTotalCapacity ?? 0) / 1_048_576
            return String(format: "可用 %.1f MB  总计 %.0f MB  (沙盒)", free, total)

        case "which":
            guard let c = args.first else { return "用法: which <命令>" }
            let known = ["ls","cd","pwd","cat","head","tail","wc","mkdir","rm","mv",
                         "cp","echo","grep","find","js","python","python3","py","sh",
                         "curl","env","date","sed","sort","uniq","tr","base64",
                         "sha256sum","md5","diff","tree","stat","touch","df","du"]
            return known.contains(c) ? "\(c): builtin (minislite)" : "\(c): 未找到"

        case "export", "alias":
            return "\(cmd): 本控制台无环境变量持久化，直接写完整命令即可"

        default:
            return cmd
        }
    }
}

// MARK: - 共享根目录

enum ToolRunnerWorkRoot {
    static let url: URL = {
        let d = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("work", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }()
}

final class ToolRunnerWrite {
    static let shared = ToolRunnerWrite()
    func touch(_ f: String) -> String {
        let u = ToolRunnerWorkRoot.url.appendingPathComponent(f)
        try? FileManager.default.createDirectory(at: u.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        if !FileManager.default.fileExists(atPath: u.path) {
            FileManager.default.createFile(atPath: u.path, contents: Data())
        }
        return ""
    }
}
