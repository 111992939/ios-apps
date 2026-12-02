import Foundation

/// 统一的模型响应
struct LLMReply {
    var text: String = ""
    var toolCalls: [ToolCall] = []
}

enum LLMError: LocalizedError {
    case noKey, badURL, http(Int, String), decode(String)
    var errorDescription: String? {
        switch self {
        case .noKey:            return "未填写 API Key"
        case .badURL:           return "Base URL 无效"
        case .http(let c, let s): return "HTTP \(c): \(s)"
        case .decode(let s):    return "解析失败: \(s)"
        }
    }
}

actor LLMService {
    static let shared = LLMService()

    private let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 120
        c.timeoutIntervalForResource = 300
        return URLSession(configuration: c)
    }()

    // MARK: 入口

    func chat(provider: Provider, key: String,
              system: String,
              messages: [ChatMessage],
              tools: [ToolSpec]) async throws -> LLMReply {

        guard !key.isEmpty else { throw LLMError.noKey }

        switch provider.kind {
        case .openAI:    return try await openAI(provider, key, system, messages, tools)
        case .anthropic: return try await anthropic(provider, key, system, messages, tools)
        case .gemini:    return try await gemini(provider, key, system, messages, tools)
        }
    }

    // MARK: 工具 schema

    private func schema(_ t: ToolSpec) -> [String: Any] {
        ["type": "object",
         "properties": t.parameters,
         "required": t.required]
    }

    // MARK: OpenAI 兼容

    private func openAI(_ p: Provider, _ key: String, _ system: String,
                        _ msgs: [ChatMessage], _ tools: [ToolSpec]) async throws -> LLMReply {
        guard let url = LLMService.openAIEndpoint(p.baseURL) else {
            throw LLMError.badURL
        }

        var body: [String: Any] = [
            "model": p.model,
            "messages": openAIMessages(system, msgs)
        ]
        if !tools.isEmpty {
            body["tools"] = tools.map {
                ["type": "function",
                 "function": ["name": $0.name,
                              "description": $0.description,
                              "parameters": schema($0)]]
            }
        }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, resp) = try await session.data(for: req)
        try checkHTTP(resp, data)

        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = obj["choices"] as? [[String: Any]],
              let msg = choices.first?["message"] as? [String: Any] else {
            throw LLMError.decode(String(data: data.prefix(300), encoding: .utf8) ?? "")
        }

        var reply = LLMReply()
        reply.text = msg["content"] as? String ?? ""
        if let tcs = msg["tool_calls"] as? [[String: Any]] {
            for tc in tcs {
                guard let fn = tc["function"] as? [String: Any],
                      let name = fn["name"] as? String else { continue }
                let id = tc["id"] as? String ?? UUID().uuidString
                let args = fn["arguments"] as? String ?? "{}"
                reply.toolCalls.append(ToolCall(id: id, name: name, arguments: args))
            }
        }
        return reply
    }

    private func openAIMessages(_ system: String, _ msgs: [ChatMessage]) -> [[String: Any]] {
        var out: [[String: Any]] = []
        if !system.isEmpty { out.append(["role": "system", "content": system]) }
        for m in msgs {
            switch m.role {
            case .user, .system:
                out.append(["role": "user", "content": m.text])
            case .assistant:
                var d: [String: Any] = ["role": "assistant", "content": m.text]
                if !m.toolCalls.isEmpty {
                    d["tool_calls"] = m.toolCalls.map {
                        ["id": $0.id, "type": "function",
                         "function": ["name": $0.name, "arguments": $0.arguments]]
                    }
                    if m.text.isEmpty { d["content"] = NSNull() }
                }
                out.append(d)
            case .tool:
                out.append(["role": "tool",
                            "tool_call_id": m.toolCallID ?? "",
                            "content": m.text])
            }
        }
        return out
    }

    // MARK: Anthropic

    private func anthropic(_ p: Provider, _ key: String, _ system: String,
                           _ msgs: [ChatMessage], _ tools: [ToolSpec]) async throws -> LLMReply {
        guard let url = LLMService.anthropicEndpoint(p.baseURL) else {
            throw LLMError.badURL
        }

        var body: [String: Any] = [
            "model": p.model,
            "max_tokens": 4096,
            "messages": anthropicMessages(msgs)
        ]
        if !system.isEmpty { body["system"] = system }
        if !tools.isEmpty {
            body["tools"] = tools.map {
                ["name": $0.name, "description": $0.description, "input_schema": schema($0)]
            }
        }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(key, forHTTPHeaderField: "x-api-key")
        req.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, resp) = try await session.data(for: req)
        try checkHTTP(resp, data)

        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let blocks = obj["content"] as? [[String: Any]] else {
            throw LLMError.decode(String(data: data.prefix(300), encoding: .utf8) ?? "")
        }

        var reply = LLMReply()
        for b in blocks {
            switch b["type"] as? String {
            case "text":
                reply.text += (b["text"] as? String ?? "")
            case "tool_use":
                guard let name = b["name"] as? String else { continue }
                let id = b["id"] as? String ?? UUID().uuidString
                let input = b["input"] ?? [:]
                let args = (try? JSONSerialization.data(withJSONObject: input))
                    .flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
                reply.toolCalls.append(ToolCall(id: id, name: name, arguments: args))
            default: break
            }
        }
        return reply
    }

    private func anthropicMessages(_ msgs: [ChatMessage]) -> [[String: Any]] {
        var out: [[String: Any]] = []
        for m in msgs {
            switch m.role {
            case .user, .system:
                out.append(["role": "user", "content": m.text])
            case .assistant:
                var parts: [[String: Any]] = []
                if !m.text.isEmpty { parts.append(["type": "text", "text": m.text]) }
                for tc in m.toolCalls {
                    let input = (try? JSONSerialization.jsonObject(
                        with: Data(tc.arguments.utf8))) ?? [:]
                    parts.append(["type": "tool_use", "id": tc.id,
                                  "name": tc.name, "input": input])
                }
                if parts.isEmpty { parts = [["type": "text", "text": " "]] }
                out.append(["role": "assistant", "content": parts])
            case .tool:
                out.append(["role": "user", "content": [
                    ["type": "tool_result",
                     "tool_use_id": m.toolCallID ?? "",
                     "content": m.text]
                ]])
            }
        }
        return out
    }

    // MARK: Gemini

    private func gemini(_ p: Provider, _ key: String, _ system: String,
                        _ msgs: [ChatMessage], _ tools: [ToolSpec]) async throws -> LLMReply {
        guard let url = LLMService.geminiEndpoint(p.baseURL, p.model, key) else {
            throw LLMError.badURL
        }

        var body: [String: Any] = ["contents": geminiContents(msgs)]
        if !system.isEmpty {
            body["systemInstruction"] = ["parts": [["text": system]]]
        }
        if !tools.isEmpty {
            body["tools"] = [["functionDeclarations": tools.map {
                ["name": $0.name, "description": $0.description, "parameters": schema($0)]
            }]]
        }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, resp) = try await session.data(for: req)
        try checkHTTP(resp, data)

        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let cands = obj["candidates"] as? [[String: Any]],
              let content = cands.first?["content"] as? [String: Any],
              let parts = content["parts"] as? [[String: Any]] else {
            throw LLMError.decode(String(data: data.prefix(300), encoding: .utf8) ?? "")
        }

        var reply = LLMReply()
        for part in parts {
            if let t = part["text"] as? String { reply.text += t }
            if let fc = part["functionCall"] as? [String: Any],
               let name = fc["name"] as? String {
                let args = (try? JSONSerialization.data(withJSONObject: fc["args"] ?? [:]))
                    .flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
                reply.toolCalls.append(ToolCall(id: UUID().uuidString,
                                                name: name, arguments: args))
            }
        }
        return reply
    }

    private func geminiContents(_ msgs: [ChatMessage]) -> [[String: Any]] {
        var out: [[String: Any]] = []
        for m in msgs {
            switch m.role {
            case .user, .system:
                out.append(["role": "user", "parts": [["text": m.text]]])
            case .assistant:
                var parts: [[String: Any]] = []
                if !m.text.isEmpty { parts.append(["text": m.text]) }
                for tc in m.toolCalls {
                    let args = (try? JSONSerialization.jsonObject(
                        with: Data(tc.arguments.utf8))) ?? [:]
                    parts.append(["functionCall": ["name": tc.name, "args": args]])
                }
                if parts.isEmpty { parts = [["text": " "]] }
                out.append(["role": "model", "parts": parts])
            case .tool:
                let obj = (try? JSONSerialization.jsonObject(
                    with: Data(m.text.utf8))) ?? ["result": m.text]
                out.append(["role": "user", "parts": [
                    ["functionResponse": ["name": m.toolName ?? "tool",
                                          "response": ["result": obj]]]
                ]])
            }
        }
        return out
    }

    // MARK: 余额（DeepSeek）

    func deepseekBalance(key: String, baseURL: String) async throws -> BalanceResult {
        guard !key.isEmpty else { throw LLMError.noKey }
        guard let url = LLMService.balanceEndpoint(baseURL) else {
            throw LLMError.badURL
        }

        var req = URLRequest(url: url)
        req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        let (data, resp) = try await session.data(for: req)
        try checkHTTP(resp, data)

        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw LLMError.decode("非 JSON")
        }
        let avail = obj["is_available"] as? Bool ?? false
        var infos: [BalanceInfo] = []
        for b in (obj["balance_infos"] as? [[String: Any]] ?? []) {
            infos.append(BalanceInfo(
                currency: b["currency"] as? String ?? "?",
                total:    b["total_balance"] as? String ?? "-",
                granted:  b["granted_balance"] as? String ?? "-",
                toppedUp: b["topped_up_balance"] as? String ?? "-"))
        }
        return BalanceResult(available: avail, infos: infos)
    }

    // MARK: 端点构造（统一处理 /v1 与完整 URL）

    private static func trim(_ s: String) -> String {
        var b = s.trimmingCharacters(in: .whitespacesAndNewlines)
        while b.hasSuffix("/") { b.removeLast() }
        return b
    }

    static func openAIEndpoint(_ raw: String) -> URL? {
        let b = trim(raw)
        guard !b.isEmpty else { return nil }
        if b.hasSuffix("/chat/completions") { return URL(string: b) }
        if b.hasSuffix("/v1") || b.contains("/v1/") {
            return URL(string: b + "/chat/completions")
        }
        return URL(string: b + "/v1/chat/completions")
    }

    static func openAIModelsEndpoint(_ raw: String) -> URL? {
        let b = trim(raw)
        guard !b.isEmpty else { return nil }
        if b.hasSuffix("/models") { return URL(string: b) }
        if b.hasSuffix("/v1") || b.contains("/v1/") {
            return URL(string: b + "/models")
        }
        return URL(string: b + "/v1/models")
    }

    static func anthropicEndpoint(_ raw: String) -> URL? {
        var b = trim(raw)
        guard !b.isEmpty else { return nil }
        if b.hasSuffix("/messages") { return URL(string: b) }
        if b.hasSuffix("/v1") { b.removeLast(3) }
        return URL(string: b + "/v1/messages")
    }

    static func anthropicModelsEndpoint(_ raw: String) -> URL? {
        var b = trim(raw)
        guard !b.isEmpty else { return nil }
        if b.hasSuffix("/v1") { b.removeLast(3) }
        return URL(string: b + "/v1/models?limit=100")
    }

    static func geminiEndpoint(_ raw: String, _ model: String, _ key: String) -> URL? {
        var b = trim(raw)
        guard !b.isEmpty else { return nil }
        if b.hasSuffix("/v1beta") { b.removeLast(7) }
        let m = model.replacingOccurrences(of: "models/", with: "")
        return URL(string: "\(b)/v1beta/models/\(m):generateContent?key=\(key)")
    }

    static func geminiModelsEndpoint(_ raw: String, _ key: String) -> URL? {
        var b = trim(raw)
        guard !b.isEmpty else { return nil }
        if b.hasSuffix("/v1beta") { b.removeLast(7) }
        return URL(string: "\(b)/v1beta/models?key=\(key)&pageSize=200")
    }

    static func balanceEndpoint(_ raw: String) -> URL? {
        var b = trim(raw)
        guard !b.isEmpty else { return nil }
        if b.hasSuffix("/v1") { b.removeLast(3) }
        return URL(string: b + "/user/balance")
    }

    // MARK: 拉取可用模型

    func fetchModels(provider: Provider, key: String) async throws -> [String] {
        guard !key.isEmpty else { throw LLMError.noKey }

        switch provider.kind {
        case .openAI:
            guard let u = Self.openAIModelsEndpoint(provider.baseURL) else {
                throw LLMError.badURL
            }
            var r = URLRequest(url: u)
            r.timeoutInterval = 25
            r.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
            let (d, resp) = try await session.data(for: r)
            try checkHTTP(resp, d)
            guard let obj = try JSONSerialization.jsonObject(with: d) as? [String: Any]
            else { throw LLMError.decode("models 非 JSON") }
            let arr = (obj["data"] as? [[String: Any]])
                ?? (obj["models"] as? [[String: Any]]) ?? []
            let ids = arr.compactMap { ($0["id"] as? String) ?? ($0["name"] as? String) }
            if ids.isEmpty {
                throw LLMError.decode("返回里没有模型字段")
            }
            return ids.sorted()

        case .anthropic:
            guard let u = Self.anthropicModelsEndpoint(provider.baseURL) else {
                throw LLMError.badURL
            }
            var r = URLRequest(url: u)
            r.timeoutInterval = 25
            r.setValue(key, forHTTPHeaderField: "x-api-key")
            r.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
            let (d, resp) = try await session.data(for: r)
            try checkHTTP(resp, d)
            guard let obj = try JSONSerialization.jsonObject(with: d) as? [String: Any],
                  let arr = obj["data"] as? [[String: Any]] else {
                throw LLMError.decode("models 结构异常")
            }
            return arr.compactMap { $0["id"] as? String }.sorted()

        case .gemini:
            guard let u = Self.geminiModelsEndpoint(provider.baseURL, key) else {
                throw LLMError.badURL
            }
            var r = URLRequest(url: u)
            r.timeoutInterval = 25
            let (d, resp) = try await session.data(for: r)
            try checkHTTP(resp, d)
            guard let obj = try JSONSerialization.jsonObject(with: d) as? [String: Any],
                  let arr = obj["models"] as? [[String: Any]] else {
                throw LLMError.decode("models 结构异常")
            }
            return arr.compactMap { ($0["name"] as? String)?
                .replacingOccurrences(of: "models/", with: "") }
                .filter { !$0.contains("embedding") }
                .sorted()
        }
    }

    // MARK: 工具

    private func checkHTTP(_ resp: URLResponse, _ data: Data) throws {
        guard let h = resp as? HTTPURLResponse else { return }
        guard (200..<300).contains(h.statusCode) else {
            let s = String(data: data.prefix(400), encoding: .utf8) ?? ""
            throw LLMError.http(h.statusCode, s)
        }
    }
}
