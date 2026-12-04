import Foundation
import JavaScriptCore

// MARK: - 插件模型

struct PluginTool: Codable, Identifiable {
    var id: String { name }
    var name: String
    var description: String = ""
    /// 简化参数表：{"city": "string: 城市名", "days": "integer: 天数"}
    var params: [String: String] = [:]
    var required: [String] = []
    /// JavaScript 代码，可用 args / httpGet / log
    var script: String

    /// 转成 JSON Schema
    var schema: [String: Any] {
        var props: [String: Any] = [:]
        for (k, v) in params {
            let parts = v.split(separator: ":", maxSplits: 1).map {
                $0.trimmingCharacters(in: .whitespaces)
            }
            let type = parts.first?.lowercased() ?? "string"
            let desc = parts.count > 1 ? parts[1] : ""
            props[k] = ["type": type, "description": desc]
        }
        return props
    }
}

struct Plugin: Codable, Identifiable {
    var id = UUID()
    var name: String
    var version: String = "1.0"
    var author: String = ""
    var summary: String = ""
    var enabled: Bool = true
    var tools: [PluginTool] = []
    /// 来源文件名，便于删除
    var fileName: String = ""

    enum CodingKeys: String, CodingKey {
        case id, name, version, author, enabled, tools, fileName
        case summary = "description"
    }
}

// MARK: - 工具注册表（线程安全缓存）

final class PluginRegistry {
    private static let lock = NSLock()
    private static var _specs: [ToolSpec] = []
    private static var _tools: [String: PluginTool] = [:]

    static var specs: [ToolSpec] {
        lock.lock(); defer { lock.unlock() }
        return _specs
    }

    static func tool(named name: String) -> PluginTool? {
        lock.lock(); defer { lock.unlock() }
        return _tools[name]
    }

    static func update(tools: [PluginTool]) {
        lock.lock(); defer { lock.unlock() }
        var specs: [ToolSpec] = []
        var map: [String: PluginTool] = [:]
        for t in tools {
            specs.append(ToolSpec(name: t.name,
                                  description: t.description,
                                  parameters: t.schema,
                                  required: t.required))
            map[t.name] = t
        }
        _specs = specs
        _tools = map
    }
}

// MARK: - 执行器

/// 在 JavaScriptCore 里跑插件脚本。
/// 只注入 args / httpGet / log / b64，不注入文件系统或任意系统调用。
enum PluginRunner {

    static func run(_ tool: PluginTool, arguments: String) async -> String {
        let args = (try? JSONSerialization.jsonObject(with: Data(arguments.utf8)))
            as? [String: Any] ?? [:]

        guard let ctx = JSContext() else { return "error: 无法创建 JS 环境" }
        var errText: String?
        ctx.exceptionHandler = { _, ex in
            errText = ex?.toString() ?? "unknown"
        }

        // args
        let argsJSON = (try? JSONSerialization.data(withJSONObject: args))
            .flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        ctx.evaluateScript("var args = \(argsJSON);")

        // httpGet（同步，带超时）
        let httpGet: @convention(block) (String) -> String = { urlStr in
            guard let u = URL(string: urlStr) else { return "" }
            var out = ""
            let sem = DispatchSemaphore(value: 0)
            var req = URLRequest(url: u)
            req.timeoutInterval = 25
            req.setValue("Lumo-Plugin/1.0", forHTTPHeaderField: "User-Agent")
            URLSession.shared.dataTask(with: req) { d, _, _ in
                if let d = d { out = String(data: d, encoding: .utf8) ?? "" }
                sem.signal()
            }.resume()
            _ = sem.wait(timeout: .now() + 30)
            return out
        }
        ctx.setObject(httpGet, forKeyedSubscript: "httpGet" as NSString)

        // httpPost
        let httpPost: @convention(block) (String, String, String) -> String =
        { urlStr, body, contentType in
            guard let u = URL(string: urlStr) else { return "" }
            var out = ""
            let sem = DispatchSemaphore(value: 0)
            var req = URLRequest(url: u)
            req.httpMethod = "POST"
            req.timeoutInterval = 25
            req.setValue(contentType.isEmpty ? "application/json" : contentType,
                         forHTTPHeaderField: "Content-Type")
            req.httpBody = Data(body.utf8)
            URLSession.shared.dataTask(with: req) { d, _, _ in
                if let d = d { out = String(data: d, encoding: .utf8) ?? "" }
                sem.signal()
            }.resume()
            _ = sem.wait(timeout: .now() + 30)
            return out
        }
        ctx.setObject(httpPost, forKeyedSubscript: "httpPost" as NSString)

        // b64 编解码
        let toB64: @convention(block) (String) -> String = { s in
            Data(s.utf8).base64EncodedString()
        }
        let fromB64: @convention(block) (String) -> String = { s in
            Data(base64Encoded: s).flatMap { String(data: $0, encoding: .utf8) } ?? ""
        }
        ctx.setObject(toB64, forKeyedSubscript: "toBase64" as NSString)
        ctx.setObject(fromB64, forKeyedSubscript: "fromBase64" as NSString)

        // log
        let logBlock: @convention(block) (String) -> Void = { s in
            Task { @MainActor in Console.shared.append(.output, "[plugin] \(s)") }
        }
        let console = JSValue(newObjectIn: ctx)
        console?.setObject(logBlock, forKeyedSubscript: "log" as NSString)
        ctx.setObject(console, forKeyedSubscript: "console" as NSString)

        // 包装成函数，支持 return
        let wrapped = """
        (function(args){
          try {
            \(tool.script)
          } catch (e) {
            return "error: " + (e && e.message ? e.message : String(e));
          }
        })(args)
        """

        let result = ctx.evaluateScript(wrapped)
        if let e = errText, !e.isEmpty {
            return "error: \(e)"
        }
        if let r = result, !r.isUndefined, !r.isNull {
            if let s = r.toString() { return s }
        }
        return "(插件没有返回值)"
    }
}

// MARK: - 容错解码（JSON 里缺字段也能读）

extension PluginTool {
    enum CodingKeys: String, CodingKey {
        case name, description, params, required, script
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? "unnamed"
        description = try c.decodeIfPresent(String.self, forKey: .description) ?? ""
        params = try c.decodeIfPresent([String: String].self, forKey: .params) ?? [:]
        required = try c.decodeIfPresent([String].self, forKey: .required) ?? []
        script = try c.decodeIfPresent(String.self, forKey: .script) ?? ""
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(name, forKey: .name)
        try c.encode(description, forKey: .description)
        try c.encode(params, forKey: .params)
        try c.encode(required, forKey: .required)
        try c.encode(script, forKey: .script)
    }
}

extension Plugin {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? "未命名插件"
        version = try c.decodeIfPresent(String.self, forKey: .version) ?? "1.0"
        author = try c.decodeIfPresent(String.self, forKey: .author) ?? ""
        summary = try c.decodeIfPresent(String.self, forKey: .summary) ?? ""
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        tools = try c.decodeIfPresent([PluginTool].self, forKey: .tools) ?? []
        fileName = try c.decodeIfPresent(String.self, forKey: .fileName) ?? ""
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(name, forKey: .name)
        try c.encode(version, forKey: .version)
        try c.encode(author, forKey: .author)
        try c.encode(summary, forKey: .summary)
        try c.encode(enabled, forKey: .enabled)
        try c.encode(tools, forKey: .tools)
    }
}
