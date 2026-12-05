import Foundation
import JavaScriptCore
import UIKit
import AVFoundation

/// 工具执行器：模型通过 tool_call 调用这里
actor ToolRunner {
    static let shared = ToolRunner()

    let workRoot: URL = {
        let d = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("work", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }()

    // MARK: 工具清单

    private static let baseSpecsValue: [ToolSpec] = [
        ToolSpec(name: "console_exec",
                 description: "在 App 内置控制台执行命令。支持 ls/cd/pwd/cat/head/tail/wc/mkdir/rm/mv/cp/echo/grep/find/js/curl/env/date。工作目录为 App 沙盒。",
                 parameters: ["command": ["type": "string", "description": "要执行的完整命令"]],
                 required: ["command"]),
        ToolSpec(name: "fs_list",
                 description: "列出工作区某个目录下的文件。",
                 parameters: ["path": ["type": "string", "description": "相对路径，默认 /"]],
                 required: []),
        ToolSpec(name: "fs_read",
                 description: "读取文本文件内容。",
                 parameters: ["path": ["type": "string", "description": "相对路径"]],
                 required: ["path"]),
        ToolSpec(name: "fs_write",
                 description: "写入文本文件，自动创建父目录。用于生成网页、代码。",
                 parameters: ["path": ["type": "string", "description": "相对路径"],
                              "content": ["type": "string", "description": "文件内容"]],
                 required: ["path", "content"]),
        ToolSpec(name: "http_request",
                 description: "发起 HTTP 请求，返回状态码、响应头和正文（超过 20KB 截断）。",
                 parameters: ["url": ["type": "string"],
                              "method": ["type": "string", "description": "GET/POST/PUT/DELETE，默认 GET"],
                              "headers": ["type": "string", "description": "可选，JSON 对象字符串"],
                              "body": ["type": "string", "description": "可选，请求体"]],
                 required: ["url"]),
        ToolSpec(name: "js_eval",
                 description: "用 JavaScriptCore 执行 JS 代码并返回结果。内置 httpGet(url) 同步函数。",
                 parameters: ["code": ["type": "string"]],
                 required: ["code"]),
        ToolSpec(name: "deepseek_balance",
                 description: "查询 DeepSeek 账户余额。",
                 parameters: ["key": ["type": "string", "description": "可选，不填则用当前配置的 Key"],
                              "base_url": ["type": "string", "description": "可选"]],
                 required: []),
        ToolSpec(name: "clipboard",
                 description: "读写系统剪贴板。",
                 parameters: ["action": ["type": "string", "description": "read 或 write"],
                              "text": ["type": "string", "description": "write 时必填"]],
                 required: ["action"]),
        ToolSpec(name: "speak",
                 description: "用系统语音朗读文本。",
                 parameters: ["text": ["type": "string"]],
                 required: ["text"]),
        ToolSpec(name: "device_info",
                 description: "获取设备型号、系统版本、可用空间、App 版本。",
                 parameters: [:], required: []),

        ToolSpec(name: "spawn_subagent",
                 description: """
                 派发独立的子 agent。子 agent 有自己的上下文和工具权限，不会污染当前对话。\
                 默认阻塞等待结果；把 wait 设为 false 可并行派发多个，之后用 subagent_wait 收集。\
                 适合：并行抓多个网页、批量生成文件、独立调研。
                 """,
                 parameters: [
                    "title": ["type": "string", "description": "子任务简称"],
                    "prompt": ["type": "string", "description": "完整任务说明（子 agent 看不到当前对话）"],
                    "tools": ["type": "string", "description": "逗号分隔的允许工具名，留空=全部"],
                    "max_rounds": ["type": "integer", "description": "最大轮数，默认 6"],
                    "wait": ["type": "boolean", "description": "是否阻塞等待，默认 true"]
                 ],
                 required: ["title", "prompt"]),

        ToolSpec(name: "python_exec",
                 description: """
                 执行 Python 代码（CPython 经 Pyodide 编译为 WebAssembly，跑在 App 内置运行时）。\
                 支持标准库；装第三方包：import micropip; await micropip.install('numpy')。\
                 首次调用需下载运行时（约 10MB），之后有缓存。
                 """,
                 parameters: ["code": ["type": "string", "description": "完整 Python 代码"]],
                 required: ["code"]),

        ToolSpec(name: "subagent_wait",
                 description: "等待已派发的子 agent 完成并返回结果。ids 留空表示等待全部。",
                 parameters: ["ids": ["type": "string", "description": "逗号分隔的任务 id 前缀"]],
                 required: []),

        ToolSpec(name: "subagent_list",
                 description: "列出所有子 agent 任务及其状态。",
                 parameters: [:], required: []),

        ToolSpec(name: "open_url",
                 description: "在 App 内置浏览器中打开网页给用户看（会弹出面板）。适合展示你生成的页面、查到的资料。",
                 parameters: ["url": ["type": "string", "description": "完整网址"]],
                 required: ["url"]),

        ToolSpec(name: "browser_navigate",
                 description: "在内置浏览器打开网址并等页面加载完。用户能实时看到画面。返回标题。",
                 parameters: ["url": ["type": "string"]],
                 required: ["url"]),

        ToolSpec(name: "browser_text",
                 description: "读取当前网页的正文和可见链接，用于理解页面内容。",
                 parameters: ["limit": ["type": "integer", "description": "默认 6000 字"]],
                 required: []),

        ToolSpec(name: "browser_click",
                 description: "在当前网页点击元素。selector 可以填 CSS 选择器，也可以直接填按钮/链接的文字。",
                 parameters: ["selector": ["type": "string", "description": "CSS 选择器或链接文字"]],
                 required: ["selector"]),

        ToolSpec(name: "browser_type",
                 description: "在当前网页的输入框里输入文字（会触发 input 事件）。",
                 parameters: ["selector": ["type": "string"],
                              "text": ["type": "string"]],
                 required: ["selector", "text"]),

        ToolSpec(name: "browser_scroll",
                 description: "滚动当前网页。dy 为正向下、为负向上，单位像素。",
                 parameters: ["dy": ["type": "integer"]],
                 required: ["dy"]),

        ToolSpec(name: "browser_back",
                 description: "网页后退一页。",
                 parameters: [:], required: []),

        ToolSpec(name: "web_read",
                 description: "抓取网页并返回去掉标签后的正文（最多 8000 字）。用于阅读文章、文档、搜索结果。",
                 parameters: ["url": ["type": "string"],
                              "max_chars": ["type": "integer", "description": "默认 8000"]],
                 required: ["url"])
    ]

    /// 全部工具 = 基础 + 记忆 + 技能 + 系统 + 安装 + 提问 + 插件
    static var specs: [ToolSpec] {
        var all = baseSpecsValue
        all += memorySpecs
        all += skillSpecs
        all += systemSpecs
        all += installSpecs
        all.append(askSpec)
        all += PluginRegistry.specs
        return all
    }

    // MARK: 分发

    func run(name: String, arguments: String) async -> String {
        let args = (try? JSONSerialization.jsonObject(with: Data(arguments.utf8)))
            as? [String: Any] ?? [:]

        switch name {
        case "console_exec":
            let cmd = args["command"] as? String ?? ""
            guard !cmd.isEmpty else { return "error: 缺少 command" }
            // 优先用真 bash（washm WASM）；未就绪时回退到内置解释器
            let bash = await BashKernel.shared.run(cmd)
            if bash.hasPrefix("error: shell 未就绪") {
                return await Console.shared.exec(cmd)
            }
            // 把宿主 work/ 里的脚本同步进去，便于 sh xxx.sh
            return bash

        case "fs_list":
            return list(args["path"] as? String ?? "/")

        case "fs_read":
            guard let p = args["path"] as? String else { return "error: 缺少 path" }
            return read(p)

        case "fs_write":
            guard let p = args["path"] as? String,
                  let c = args["content"] as? String else { return "error: 缺少参数" }
            return write(p, c)

        case "http_request":
            return await http(args)

        case "js_eval":
            return jsEval(args["code"] as? String ?? "")

        case "deepseek_balance":
            return await balance(args)

        case "clipboard":
            return clip(args)

        case "speak":
            let t = args["text"] as? String ?? ""
            await MainActor.run { Speech.shared.say(t) }
            return "已朗读 \(t.count) 字"

        case "device_info":
            return deviceInfo()

        // MARK: 记忆

        case "memory_write":
            let content = args["content"] as? String ?? ""
            guard !content.isEmpty else { return "error: 缺少 content" }
            let toGlobal = args["global"] as? Bool ?? false
            await MainActor.run {
                if toGlobal { MemoryStore.shared.appendGlobal(content) }
                else { MemoryStore.shared.appendDaily(content) }
            }
            return toGlobal ? "已追加到 GLOBAL.md" : "已写入今日日志"

        case "memory_get":
            let kw = (args["keywords"] as? String ?? "")
                .split(separator: " ").map(String.init)
            let scope = args["scope"] as? String ?? "all"
            return await MainActor.run {
                MemoryStore.shared.search(kw, scope: scope)
            }

        // MARK: 技能

        case "skill_list":
            let list = await MainActor.run { SkillStore.shared.skills }
            if list.isEmpty { return "没有已安装的技能" }
            return list.map { "\($0.name) — \($0.desc)" }.joined(separator: "\n")

        case "skill_read":
            let n = args["name"] as? String ?? ""
            let s = await MainActor.run { SkillStore.shared.skill(named: n) }
            guard let s = s else { return "error: 没有技能「\(n)」" }
            return "# 技能 \(s.name)\n\(s.desc)\n\n\(s.body)"

        // MARK: 系统能力

        case "calendar_list":
            return await SystemTools.shared.calendarList(days: args["days"] as? Int ?? 7)

        case "calendar_add":
            guard let t = args["title"] as? String,
                  let ds = args["start"] as? String,
                  let d = ToolRunner.parseDate(ds) else {
                return "error: 需要 title 与 start(yyyy-MM-dd HH:mm)"
            }
            return await SystemTools.shared.addEvent(
                title: t, start: d, minutes: args["minutes"] as? Int ?? 60)

        case "reminder_list":
            return await SystemTools.shared.reminderList()

        case "reminder_add":
            guard let t = args["title"] as? String else { return "error: 缺少 title" }
            let due = (args["due"] as? String).flatMap { ToolRunner.parseDate($0) }
            return await SystemTools.shared.addReminder(title: t, due: due)

        case "notify":
            return await SystemTools.shared.notify(
                title: args["title"] as? String ?? "MinisLite",
                body: args["body"] as? String ?? "",
                seconds: args["seconds"] as? Double ?? 3)

        case "ocr":
            return await SystemTools.shared.ocr(path: args["path"] as? String ?? "")

        case "location":
            return await SystemTools.shared.location()

        case "python_exec":
            let code = args["code"] as? String ?? ""
            guard !code.isEmpty else { return "error: 缺少 code" }
            return await PythonRunner.shared.run(code)

        case "spawn_subagent":
            return await spawnSub(args)

        case "subagent_wait":
            return await waitSubs(args["ids"] as? String ?? "")

        case "subagent_list":
            return await listSubs()

        case "open_url":
            let u = args["url"] as? String ?? ""
            guard !u.isEmpty else { return "error: 缺少 url" }
            let allow = await MainActor.run {
                UserDefaults.standard.object(forKey: "pref.autoWeb") as? Bool ?? true
            }
            if allow {
                await MainActor.run { BrowserBus.shared.open(u) }
                return "已在内置浏览器打开：\(u)"
            }
            return "网页地址：\(u)（自动弹窗已关闭，用户可在浏览器页手动打开）"

        case "web_read":
            return await webRead(args)

        case "browser_navigate":
            return await BrowserBus.shared.navigate(args["url"] as? String ?? "")

        case "browser_text":
            return await BrowserBus.shared.readText(
                limit: args["limit"] as? Int ?? 6000)

        case "browser_click":
            return await BrowserBus.shared.click(args["selector"] as? String ?? "")

        case "browser_type":
            return await BrowserBus.shared.typeText(
                args["selector"] as? String ?? "",
                args["text"] as? String ?? "")

        case "browser_scroll":
            return await BrowserBus.shared.scroll(args["dy"] as? Int ?? 400)

        case "browser_back":
            return await BrowserBus.shared.goBack()

        case "ask_user":
            let q = args["question"] as? String ?? "请选择"
            let raw = args["options"] as? String ?? ""
            let opts = raw.split(separator: "|")
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            let multi = args["multi"] as? Bool ?? false
            guard !opts.isEmpty else {
                return "error: 至少要给一个选项"
            }
            return await AskBus.shared.ask(AskBus.Question(
                prompt: q,
                options: Array(opts.prefix(4)),
                multiSelect: multi,
                allowOther: true))

        case "install_app":
            return await installApp(args)

        case "share_file":
            let raw = args["path"] as? String ?? ""
            let url = resolve(raw)
            guard FileManager.default.fileExists(atPath: url.path) else {
                return "error: 找不到 \(raw)"
            }
            await MainActor.run { ShareBus.shared.share(url) }
            return "已打开分享面板"

        default:
            if let tool = PluginRegistry.tool(named: name) {
                return await PluginRunner.run(tool, arguments: arguments)
            }
            return "error: 未知工具 \(name)"
        }
    }

    // MARK: 安装

    private func installApp(_ args: [String: Any]) async -> String {
        let raw = args["path"] as? String ?? ""
        let given = args["name"] as? String ?? ""
        let name = given.isEmpty ? (raw as NSString).lastPathComponent : given

        let url = resolve(raw)
        guard FileManager.default.fileExists(atPath: url.path) else {
            return "error: 找不到文件 \(raw)（当前目录 work/）"
        }

        let answer = await AskBus.shared.ask(AskBus.Question(
            prompt: """
            要安装「\(name)」吗？

            iOS 不允许 App 内直接安装。点「允许」后会弹出分享面板，请选择「万能签」或其他签名工具完成签名安装。
            """,
            options: ["允许", "取消"],
            multiSelect: false,
            allowOther: false))

        guard answer == "允许" else {
            return "用户取消了安装"
        }
        await MainActor.run { ShareBus.shared.share(url) }
        return "已把 \(name) 交给分享面板。请在弹出的菜单里选「万能签」完成签名。"
    }

    // MARK: 文件系统

    func resolve(_ path: String) -> URL {
        let clean = path.hasPrefix("/") ? String(path.dropFirst()) : path
        return workRoot.appendingPathComponent(clean).standardizedFileURL
    }

    func list(_ path: String) -> String {
        let u = resolve(path)
        guard let items = try? FileManager.default.contentsOfDirectory(
            at: u, includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey],
            options: [.skipsHiddenFiles]) else { return "error: 无法列目录 \(path)" }
        if items.isEmpty { return "(空目录)" }
        var out: [String] = []
        for i in items.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            let v = try? i.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey])
            let isDir = v?.isDirectory ?? false
            let sz = v?.fileSize ?? 0
            out.append(isDir ? "\(i.lastPathComponent)/" : "\(i.lastPathComponent)  \(sz)B")
        }
        return out.joined(separator: "\n")
    }

    func read(_ path: String) -> String {
        let u = resolve(path)
        guard let s = try? String(contentsOf: u, encoding: .utf8) else {
            return "error: 读取失败 \(path)"
        }
        return s.count > 60000 ? String(s.prefix(60000)) + "\n…(截断)" : s
    }

    func write(_ path: String, _ content: String) -> String {
        let u = resolve(path)
        try? FileManager.default.createDirectory(at: u.deletingLastPathComponent(),
                                                 withIntermediateDirectories: true)
        do {
            try content.write(to: u, atomically: true, encoding: .utf8)
            return "已写入 \(path)（\(content.count) 字符）"
        } catch {
            return "error: \(error.localizedDescription)"
        }
    }

    // MARK: HTTP

    private func http(_ args: [String: Any]) async -> String {
        guard let s = args["url"] as? String, let url = URL(string: s) else {
            return "error: url 无效"
        }
        var req = URLRequest(url: url)
        req.httpMethod = (args["method"] as? String ?? "GET").uppercased()
        req.timeoutInterval = 45
        if let h = args["headers"] as? String,
           let d = h.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: d) as? [String: String] {
            for (k, v) in obj { req.setValue(v, forHTTPHeaderField: k) }
        }
        if let b = args["body"] as? String { req.httpBody = Data(b.utf8) }

        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            var text = String(data: data.prefix(20000), encoding: .utf8)
                ?? "(二进制 \(data.count) 字节)"
            if data.count > 20000 { text += "\n…(截断)" }
            return "HTTP \(code)\n\(text)"
        } catch {
            return "error: \(error.localizedDescription)"
        }
    }

    // MARK: JavaScriptCore

    private func jsEval(_ code: String) -> String {
        guard let ctx = JSContext() else { return "error: 无法创建 JS 上下文" }
        var errOut = ""
        ctx.exceptionHandler = { _, ex in errOut = ex?.toString() ?? "unknown" }

        // 注入同步 httpGet
        let httpGet: @convention(block) (String) -> String = { urlStr in
            guard let u = URL(string: urlStr) else { return "" }
            var out = ""
            let sem = DispatchSemaphore(value: 0)
            var req = URLRequest(url: u); req.timeoutInterval = 20
            URLSession.shared.dataTask(with: req) { d, _, _ in
                if let d = d { out = String(data: d, encoding: .utf8) ?? "" }
                sem.signal()
            }.resume()
            _ = sem.wait(timeout: .now() + 25)
            return out
        }
        ctx.setObject(httpGet, forKeyedSubscript: "httpGet" as NSString)

        // 注入 console
        let logBlock: @convention(block) (String) -> Void = { s in
            Task { @MainActor in Console.shared.append(.output, s) }
        }
        let console = JSValue(newObjectIn: ctx)
        console?.setObject(logBlock, forKeyedSubscript: "log" as NSString)
        ctx.setObject(console, forKeyedSubscript: "console" as NSString)

        let r = ctx.evaluateScript(code)
        if !errOut.isEmpty { return "JS error: \(errOut)" }
        if let r = r, !r.isUndefined {
            return r.toString() ?? "undefined"
        }
        return "(无返回值)"
    }

    // MARK: 余额

    private func balance(_ args: [String: Any]) async -> String {
        let key: String
        let base: String
        if let k = args["key"] as? String, !k.isEmpty {
            key = k
            base = args["base_url"] as? String ?? "https://api.deepseek.com"
        } else {
            let p = await MainActor.run { AppState.shared.current }
            guard let p = p else { return "error: 未配置 provider" }
            key = await MainActor.run { AppState.shared.apiKey(for: p) }
            base = p.baseURL
        }
        do {
            let r = try await LLMService.shared.deepseekBalance(key: key, baseURL: base)
            if r.infos.isEmpty { return "余额: 无数据 (available=\(r.available))" }
            return r.infos.map {
                "\($0.currency) 总余额 \($0.total)（赠金 \($0.granted) / 充值 \($0.toppedUp)）"
            }.joined(separator: "\n") + "\n可用: \(r.available ? "是" : "否")"
        } catch {
            return "error: \(error.localizedDescription)"
        }
    }

    // MARK: 网页

    private func webRead(_ args: [String: Any]) async -> String {
        guard let raw = args["url"] as? String,
              var s = raw.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed),
              let u = URL(string: s) else {
            return "error: url 无效"
        }
        _ = s
        var req = URLRequest(url: u)
        req.timeoutInterval = 30
        req.setValue(
            "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15",
            forHTTPHeaderField: "User-Agent")

        do {
            let (d, resp) = try await URLSession.shared.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            guard let html = String(data: d, encoding: .utf8) else {
                return "error: 无法解码（HTTP \(code)）"
            }
            let limit = args["max_chars"] as? Int ?? 8000
            let text = Self.stripHTML(html)
            return "HTTP \(code)\n\(String(text.prefix(limit)))"
        } catch {
            return "error: \(error.localizedDescription)"
        }
    }

    static func stripHTML(_ html: String) -> String {
        var s = html
        let patterns: [(String, String)] = [
            ("<script[^>]*>[\\s\\S]*?</script>", " "),
            ("<style[^>]*>[\\s\\S]*?</style>", " "),
            ("<!--[\\s\\S]*?-->", " "),
            ("<[^>]+>", " ")
        ]
        for (pat, rep) in patterns {
            s = s.replacingOccurrences(of: pat, with: rep,
                                       options: .regularExpression)
        }
        let entities = ["&nbsp;": " ", "&amp;": "&", "&lt;": "<",
                        "&gt;": ">", "&quot;": "\"", "&#39;": "'"]
        for (k, v) in entities { s = s.replacingOccurrences(of: k, with: v) }
        s = s.replacingOccurrences(of: "\\s+", with: " ",
                                   options: .regularExpression)
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: 子 agent

    private func spawnSub(_ args: [String: Any]) async -> String {
        let title = args["title"] as? String ?? "子任务"
        guard let prompt = args["prompt"] as? String, !prompt.isEmpty else {
            return "error: 缺少 prompt"
        }
        let raw = args["tools"] as? String ?? ""
        let allowed = raw.split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        let rounds = args["max_rounds"] as? Int ?? 6
        let wait = args["wait"] as? Bool ?? true

        var t = SubTask(title: title, prompt: prompt)
        t.allowedTools = allowed
        t.maxRounds = rounds

        let id = await MainActor.run { SubAgentPool.shared.submit(t) }

        if !wait {
            return "已派发「\(title)」id=\(id.uuidString.prefix(8))（用 subagent_wait 收集）"
        }
        return await waitOne(id)
    }

    private func waitOne(_ id: UUID) async -> String {
        for _ in 0..<600 {
            let t = await MainActor.run {
                SubAgentPool.shared.tasks.first { $0.id == id }
            }
            guard let t = t else { return "error: 任务不存在" }
            switch t.state {
            case .done, .failed, .cancelled: return format(t)
            default: try? await Task.sleep(nanoseconds: 800_000_000)
            }
        }
        return "error: 等待超时"
    }

    private func format(_ t: SubTask) -> String {
        let secs = String(format: "%.1f", t.elapsed)
        return "[\(t.title)] \(t.state.rawValue) · \(secs)s\n\(t.result)"
    }

    private func waitSubs(_ ids: String) async -> String {
        let prefixes = ids.split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
            .filter { !$0.isEmpty }

        let target = await MainActor.run {
            SubAgentPool.shared.tasks.filter { t in
                prefixes.isEmpty ||
                prefixes.contains { t.id.uuidString.lowercased().hasPrefix($0) }
            }
        }
        guard !target.isEmpty else { return "没有匹配的子 agent 任务" }

        var out: [String] = []
        for t in target {
            out.append(await waitOne(t.id))
        }
        return out.joined(separator: "\n\n")
    }

    private func listSubs() async -> String {
        let all = await MainActor.run { SubAgentPool.shared.tasks }
        guard !all.isEmpty else { return "暂无子 agent 任务" }
        return all.map {
            let secs = String(format: "%.0f", $0.elapsed)
            return "\($0.id.uuidString.prefix(8))  \($0.state.rawValue)  \(secs)s  \($0.title)"
        }.joined(separator: "\n")
    }

    // MARK: 其他

    private func clip(_ args: [String: Any]) -> String {
        let act = args["action"] as? String ?? "read"
        if act == "write" {
            let t = args["text"] as? String ?? ""
            DispatchQueue.main.async { UIPasteboard.general.string = t }
            return "已写入剪贴板"
        }
        let s = UIPasteboard.general.string ?? ""
        return s.isEmpty ? "(剪贴板为空)" : s
    }

    private func deviceInfo() -> String {
        let d = UIDevice.current
        let free = try? URL(fileURLWithPath: NSHomeDirectory())
            .resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
            .volumeAvailableCapacityForImportantUsage
        let gb = Double(free ?? 0) / 1_073_741_824
        return """
        device: \(d.model) / \(d.name)
        system: \(d.systemName) \(d.systemVersion)
        app: \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?")
        free: \(String(format: "%.1f", gb)) GB
        workdir: \(workRoot.lastPathComponent)
        """
    }
}

// MARK: - 语音

final class Speech {
    static let shared = Speech()
    private let synth = AVSpeechSynthesizer()
    func say(_ t: String) {
        let u = AVSpeechUtterance(string: t)
        u.voice = AVSpeechSynthesisVoice(language: "zh-CN")
        u.rate = 0.5
        synth.speak(u)
    }
}
