import Foundation
import WatchConnectivity
import Combine

struct WatchExchange: Identifiable, Codable {
    var id = UUID()
    var q: String
    var a: String
    var at = Date()
    var via: String = "手机"     // 手机 / 直连
}

/// 手表端：优先把手表提问转给 iPhone；手机不在附近时用同步来的密钥直连
@MainActor
final class WatchLink: NSObject, ObservableObject {
    static let shared = WatchLink()

    @Published var reachable = false
    @Published var sending = false
    @Published var reply = ""
    @Published var error: String?
    @Published var history: [WatchExchange] = []

    /// 从手机同步来的模型
    @Published var providers: [WatchProvider] = []
    @Published var activeID: String?
    @Published var syncedAt: Date?

    private var session: WCSession?

    var active: WatchProvider? {
        if let id = activeID, let p = providers.first(where: { $0.id == id }) { return p }
        return providers.first
    }

    var canDirect: Bool {
        guard let p = active else { return false }
        return !(WatchConfig.key(for: p.id) ?? "").isEmpty
    }

    func activate() {
        guard WCSession.isSupported() else {
            error = "此设备不支持 WatchConnectivity"
            return
        }
        let s = WCSession.default
        s.delegate = self
        s.activate()
        session = s
        loadHistory()
        reloadConfig()
    }

    // MARK: - 配置

    func reloadConfig() {
        providers = WatchConfig.loadProviders()
        activeID = WatchConfig.activeID ?? providers.first?.id
        syncedAt = WatchConfig.syncedAt
    }

    func select(_ p: WatchProvider) {
        activeID = p.id
        WatchConfig.activeID = p.id
    }

    func forgetAll() {
        WatchConfig.clearAll()
        providers = []
        activeID = nil
        syncedAt = nil
    }

    /// 手机端 push 过来的配置
    func applyConfig(_ ctx: [String: Any]) {
        guard ctx["type"] as? String == "config" else { return }
        guard let list = ctx["providers"] as? [[String: Any]] else { return }

        var parsed: [WatchProvider] = []
        for d in list {
            guard let id = d["id"] as? String,
                  let name = d["name"] as? String,
                  let base = d["base"] as? String,
                  let model = d["model"] as? String else { continue }
            let kind = (d["kind"] as? String) ?? "openAI"
            var p = WatchProvider(id: id, name: name, kind: kind, base: base, model: model)
            p.temperature = d["temperature"] as? Double
            p.maxTokens = d["maxTokens"] as? Int
            parsed.append(p)
        }

        let keys = (ctx["keys"] as? [String: String]) ?? [:]
        for (id, k) in keys where !k.isEmpty {
            WatchKeychain.set(k, for: id)
        }

        WatchConfig.saveProviders(parsed)
        let now = Date()
        WatchConfig.syncedAt = now
        let stillThere = activeID.map { id in parsed.contains { $0.id == id } } ?? false
        if !stillThere {
            activeID = parsed.first?.id
            WatchConfig.activeID = activeID
        }

        providers = parsed
        syncedAt = now
        error = nil
    }

    // MARK: - 提问

    func ask(_ text: String) {
        sending = true
        reply = ""
        error = nil

        if let s = session, s.isReachable {
            sendToPhone(text, s)
            return
        }

        if canDirect, let p = active, let k = WatchConfig.key(for: p.id) {
            Task { await askDirect(text, p: p, key: k) }
            return
        }

        sending = false
        if providers.isEmpty {
            error = "还没同步密钥。手机端 → 设置 → Apple Watch → 同步密钥到手表"
        } else {
            error = "手机不在附近，当前模型也没有可用密钥"
        }
    }

    private func sendToPhone(_ text: String, _ s: WCSession) {
        let payload: [String: Any] = ["type": "ask", "text": text]
        s.sendMessage(payload, replyHandler: { [weak self] r in
            Task { @MainActor in self?.handleReply(r, q: text, via: "手机") }
        }, errorHandler: { [weak self] e in
            Task { @MainActor in
                guard let self else { return }
                // 发送失败：有密钥就降级直连
                if self.canDirect, let p = self.active, let k = WatchConfig.key(for: p.id) {
                    Task { await self.askDirect(text, p: p, key: k) }
                } else {
                    self.sending = false
                    self.error = e.localizedDescription
                }
            }
        })
    }

    private func askDirect(_ text: String, p: WatchProvider, key: String) async {
        do {
            let answer = try await WatchDirect.ask(provider: p, key: key, text: text)
            handleReply(["text": answer], q: text, via: "直连")
        } catch {
            sending = false
            self.error = error.localizedDescription
        }
    }

    private func handleReply(_ d: [String: Any], q: String, via: String) {
        sending = false
        if let t = d["text"] as? String {
            reply = t
            history.insert(WatchExchange(q: q, a: t, via: via), at: 0)
            if history.count > 30 { history.removeLast() }
            saveHistory()
        } else if let e = d["error"] as? String {
            error = e
        }
    }

    // MARK: - 历史

    private func loadHistory() {
        if let d = UserDefaults.standard.data(forKey: "watch.history"),
           let v = try? JSONDecoder().decode([WatchExchange].self, from: d) {
            history = v
        }
    }

    private func saveHistory() {
        if let d = try? JSONEncoder().encode(history) {
            UserDefaults.standard.set(d, forKey: "watch.history")
        }
    }
}

extension WatchLink: WCSessionDelegate {
    nonisolated func session(_ session: WCSession,
                             activationDidCompleteWith state: WCSessionActivationState,
                             error: Error?) {
        Task { @MainActor in
            self.reachable = session.isReachable
            if let e = error { self.error = e.localizedDescription }
        }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        Task { @MainActor in self.reachable = session.isReachable }
    }

    /// 手机通过 updateApplicationContext 推来的配置
    nonisolated func session(_ session: WCSession,
                             didReceiveApplicationContext applicationContext: [String: Any]) {
        Task { @MainActor in
            self.applyConfig(applicationContext)
        }
    }

    nonisolated func session(_ session: WCSession,
                             didReceiveMessage message: [String: Any]) {
        Task { @MainActor in
            guard message["type"] as? String == "reply",
                  let t = message["text"] as? String else { return }
            self.reply = t
            self.sending = false
        }
    }

    nonisolated func session(_ session: WCSession,
                             didReceiveUserInfo userInfo: [String: Any] = [:]) {
        Task { @MainActor in
            if userInfo["type"] as? String == "config" {
                self.applyConfig(userInfo)
                return
            }
            if let t = userInfo["text"] as? String, userInfo["type"] as? String == "reply" {
                self.reply = t
                self.sending = false
            }
        }
    }
}
