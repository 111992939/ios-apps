import Foundation
import WatchConnectivity
import Combine

/// iPhone 端：接收手表的提问，转给 ChatEngine，把回复送回
@MainActor
final class PhoneWatchBridge: NSObject, ObservableObject {
    static let shared = PhoneWatchBridge()

    private var session: WCSession?

    func activate() {
        guard WCSession.isSupported() else { return }
        let s = WCSession.default
        s.delegate = self
        s.activate()
        session = s
    }

    /// 把手表的提问交给 AI
    private func handleAsk(_ text: String,
                           reply: @escaping ([String: Any]) -> Void) {
        guard let st = AppState.shared as AppState? else {
            reply(["type": "reply", "error": "App 状态异常"])
            return
        }

        // 直接复用 ChatEngine：发消息 → 等最后一条助手回复
        Task { @MainActor in
            let before = st.messages.count
            st.append(.user("（来自手表）" + text))
            st.busy = true

            guard let p = st.current, !st.apiKey(for: p).isEmpty else {
                st.busy = false
                reply(["type": "reply", "error": "手机端还没配置模型"])
                return
            }

            await ChatEngine.shared.runExternal(st, provider: p)

            st.busy = false
            let newMsgs = st.messages.dropFirst(before)
            let answer = newMsgs.last(where: { $0.role == .assistant })?.text
                ?? "（没有回复）"
            reply(["type": "reply", "text": String(answer.prefix(600))])
        }
    }
}

extension PhoneWatchBridge: WCSessionDelegate {
    nonisolated func session(_ session: WCSession,
                             activationDidCompleteWith state: WCSessionActivationState,
                             error: Error?) {}

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }

    nonisolated func session(_ session: WCSession,
                             didReceiveMessage message: [String: Any],
                             replyHandler: @escaping ([String: Any]) -> Void) {
        guard message["type"] as? String == "ask",
              let text = message["text"] as? String, !text.isEmpty else {
            replyHandler(["type": "reply", "error": "格式错误"])
            return
        }
        Task { @MainActor in
            self.handleAsk(text, reply: replyHandler)
        }
    }

    nonisolated func session(_ session: WCSession,
                             didReceiveUserInfo userInfo: [String: Any] = [:]) {
        guard userInfo["type"] as? String == "ask",
              let text = userInfo["text"] as? String else { return }
        Task { @MainActor in
            self.handleAsk(text) { r in
                try? session.transferUserInfo(r)
            }
        }
    }
}
