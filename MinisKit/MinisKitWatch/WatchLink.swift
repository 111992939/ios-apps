import Foundation
import WatchConnectivity
import Combine

struct WatchExchange: Identifiable, Codable {
    var id = UUID()
    var q: String
    var a: String
    var at = Date()
}

/// 手表端：发问题给 iPhone，收回复
@MainActor
final class WatchLink: NSObject, ObservableObject {
    static let shared = WatchLink()

    @Published var reachable = false
    @Published var sending = false
    @Published var reply = ""
    @Published var error: String?
    @Published var history: [WatchExchange] = []

    private var session: WCSession?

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
    }

    func ask(_ text: String) {
        guard let s = session else { return }
        sending = true
        reply = ""
        error = nil

        let payload: [String: Any] = ["type": "ask", "text": text]

        if s.isReachable {
            s.sendMessage(payload, replyHandler: { [weak self] r in
                Task { @MainActor in self?.handleReply(r, q: text) }
            }, errorHandler: { [weak self] e in
                Task { @MainActor in
                    self?.sending = false
                    self?.error = e.localizedDescription
                }
            })
        } else {
            // 不在附近就排队，等手机连上再发
            try? s.transferUserInfo(payload)
        }
    }

    private func handleReply(_ d: [String: Any], q: String) {
        sending = false
        if let t = d["text"] as? String {
            reply = t
            history.insert(WatchExchange(q: q, a: t), at: 0)
            if history.count > 30 { history.removeLast() }
            saveHistory()
        } else if let e = d["error"] as? String {
            error = e
        }
    }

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

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        Task { @MainActor in self.reachable = session.isReachable }
    }

    nonisolated func session(_ session: WCSession,
                             didReceiveMessage message: [String: Any]) {
        Task { @MainActor in
            if let t = message["text"] as? String, message["type"] as? String == "reply" {
                self.reply = t
                self.sending = false
            }
        }
    }

    nonisolated func session(_ session: WCSession,
                             didReceiveUserInfo userInfo: [String: Any] = [:]) {
        Task { @MainActor in
            if let t = userInfo["text"] as? String, userInfo["type"] as? String == "reply" {
                self.reply = t
                self.sending = false
            }
        }
    }
}
