import Foundation
import Security

// MARK: - 手表端的 Provider 镜像

struct WatchProvider: Identifiable, Codable, Equatable {
    var id: String
    var name: String
    var kind: String        // openAI / anthropic / gemini
    var base: String
    var model: String
    var temperature: Double? = nil
    var maxTokens: Int? = nil

    var kindLabel: String {
        switch kind {
        case "anthropic": return "Claude"
        case "gemini":    return "Gemini"
        default:          return "OpenAI"
        }
    }

    var short: String {
        let m = model.count > 18 ? String(model.prefix(17)) + "…" : model
        return m
    }
}

// MARK: - Keychain（失败回落 UserDefaults）

enum WatchKeychain {
    private static let service = "com.lumo.watch.keys"
    private static let fallbackPrefix = "watch.fbkey."

    static func set(_ value: String, for account: String) {
        let data = Data(value.utf8)
        let q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(q as CFDictionary)
        var add = q
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        let ok = SecItemAdd(add as CFDictionary, nil) == errSecSuccess
        if ok {
            UserDefaults.standard.removeObject(forKey: fallbackPrefix + account)
        } else {
            UserDefaults.standard.set(value, forKey: fallbackPrefix + account)
        }
    }

    static func get(_ account: String) -> String? {
        let q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var out: CFTypeRef?
        if SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess,
           let d = out as? Data,
           let s = String(data: d, encoding: .utf8), !s.isEmpty {
            return s
        }
        return UserDefaults.standard.string(forKey: fallbackPrefix + account)
    }

    static func delete(_ account: String) {
        let q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(q as CFDictionary)
        UserDefaults.standard.removeObject(forKey: fallbackPrefix + account)
    }
}

// MARK: - 配置落地

enum WatchConfig {
    private static let providersKey = "watch.providers.v1"
    private static let activeKey    = "watch.active.v1"
    private static let syncedAtKey  = "watch.syncedAt.v1"

    static func saveProviders(_ list: [WatchProvider]) {
        if let d = try? JSONEncoder().encode(list) {
            UserDefaults.standard.set(d, forKey: providersKey)
        }
    }

    static func loadProviders() -> [WatchProvider] {
        guard let d = UserDefaults.standard.data(forKey: providersKey),
              let v = try? JSONDecoder().decode([WatchProvider].self, from: d) else {
            return []
        }
        return v
    }

    static var activeID: String? {
        get { UserDefaults.standard.string(forKey: activeKey) }
        set {
            if let v = newValue { UserDefaults.standard.set(v, forKey: activeKey) }
            else { UserDefaults.standard.removeObject(forKey: activeKey) }
        }
    }

    static var syncedAt: Date? {
        get {
            let t = UserDefaults.standard.double(forKey: syncedAtKey)
            return t > 0 ? Date(timeIntervalSince1970: t) : nil
        }
        set {
            if let d = newValue {
                UserDefaults.standard.set(d.timeIntervalSince1970, forKey: syncedAtKey)
            } else {
                UserDefaults.standard.removeObject(forKey: syncedAtKey)
            }
        }
    }

    static func clearAll() {
        for p in loadProviders() { WatchKeychain.delete(p.id) }
        UserDefaults.standard.removeObject(forKey: providersKey)
        UserDefaults.standard.removeObject(forKey: activeKey)
        UserDefaults.standard.removeObject(forKey: syncedAtKey)
    }

    static func key(for id: String) -> String? {
        WatchKeychain.get(id)
    }
}

// MARK: - 端点规范化

enum WatchEndpoint {
    static func openAI(_ base: String) -> URL? {
        var b = base.trimmingCharacters(in: .whitespacesAndNewlines)
        while b.hasSuffix("/") { b.removeLast() }
        if b.contains("/chat/completions") { return URL(string: b) }
        if b.hasSuffix("/v1") { return URL(string: b + "/chat/completions") }
        return URL(string: b + "/v1/chat/completions")
    }

    static func anthropic(_ base: String) -> URL? {
        var b = base.trimmingCharacters(in: .whitespacesAndNewlines)
        while b.hasSuffix("/") { b.removeLast() }
        if b.contains("/v1/messages") || b.hasSuffix("/messages") { return URL(string: b) }
        if b.hasSuffix("/v1") { return URL(string: b + "/messages") }
        return URL(string: b + "/v1/messages")
    }

    static func gemini(_ base: String, model: String, key: String) -> URL? {
        var b = base.trimmingCharacters(in: .whitespacesAndNewlines)
        while b.hasSuffix("/") { b.removeLast() }
        let m = model.hasPrefix("models/") ? String(model.dropFirst(7)) : model
        let enc = key.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? key
        if b.contains(":generateContent") { return URL(string: b) }
        if b.hasSuffix("/v1beta") || b.hasSuffix("/v1") {
            return URL(string: b + "/models/\(m):generateContent?key=\(enc)")
        }
        return URL(string: b + "/v1beta/models/\(m):generateContent?key=\(enc)")
    }
}

// MARK: - 直连请求（手表自己调模型）

enum WatchDirect {
    enum Failure: LocalizedError {
        case badURL
        case http(Int, String)
        case empty

        var errorDescription: String? {
            switch self {
            case .badURL:            return "地址格式不对"
            case .http(let c, let b): return "HTTP \(c) \(b)"
            case .empty:             return "模型没返回内容"
            }
        }
    }

    static func ask(provider p: WatchProvider, key: String, text: String) async throws -> String {
        var req: URLRequest
        switch p.kind {
        case "anthropic":
            guard let u = WatchEndpoint.anthropic(p.base) else { throw Failure.badURL }
            req = URLRequest(url: u)
            req.setValue(key, forHTTPHeaderField: "x-api-key")
            req.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
            var body: [String: Any] = [
                "model": p.model,
                "max_tokens": p.maxTokens ?? 1024,
                "messages": [["role": "user", "content": text]]
            ]
            if let t = p.temperature { body["temperature"] = t }
            req.httpBody = try JSONSerialization.data(withJSONObject: body)

        case "gemini":
            guard let u = WatchEndpoint.gemini(p.base, model: p.model, key: key) else {
                throw Failure.badURL
            }
            req = URLRequest(url: u)
            var body: [String: Any] = [
                "contents": [["role": "user", "parts": [["text": text]]]]
            ]
            if let t = p.temperature {
                body["generationConfig"] = ["temperature": t]
            }
            req.httpBody = try JSONSerialization.data(withJSONObject: body)

        default:
            guard let u = WatchEndpoint.openAI(p.base) else { throw Failure.badURL }
            req = URLRequest(url: u)
            req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
            var body: [String: Any] = [
                "model": p.model,
                "messages": [["role": "user", "content": text]]
            ]
            if let t = p.temperature { body["temperature"] = t }
            if let m = p.maxTokens { body["max_tokens"] = m }
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
        }

        req.httpMethod = "POST"
        req.timeoutInterval = 60
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        let raw = String(data: data, encoding: .utf8) ?? ""

        guard code == 200 else {
            throw Failure.http(code, String(raw.prefix(160)))
        }

        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw Failure.empty
        }

        // OpenAI 兼容
        if let choices = obj["choices"] as? [[String: Any]],
           let msg = choices.first?["message"] as? [String: Any],
           let content = msg["content"] as? String {
            return content
        }
        // Anthropic
        if let content = obj["content"] as? [[String: Any]],
           let t = content.first?["text"] as? String {
            return t
        }
        // Gemini
        if let cands = obj["candidates"] as? [[String: Any]],
           let c = cands.first?["content"] as? [String: Any],
           let parts = c["parts"] as? [[String: Any]],
           let t = parts.first?["text"] as? String {
            return t
        }

        throw Failure.empty
    }
}
