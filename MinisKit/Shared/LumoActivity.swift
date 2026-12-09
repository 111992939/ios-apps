#if canImport(ActivityKit) && canImport(SwiftUI)
import Foundation
import ActivityKit


/// 主 App 与 Widget 共用：AI 正在做什么
@available(iOS 16.1, *)
struct LumoActivityAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        /// 当前状态文字（如「正在思考」「调用 fs_write」）
        var status: String
        /// 已进行的轮次
        var round: Int
        /// 模型名
        var model: String
        /// 开始时间
        var startedAt: Date
    }

    /// 会话标题
    var title: String
}

/// 统一管理灵动岛
@available(iOS 16.1, *)
@MainActor
enum LumoLive {
    private static var current: Activity<LumoActivityAttributes>?

    static func start(title: String, model: String) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        // 已有就更新
        if current != nil { return }

        let attr = LumoActivityAttributes(title: title)
        let state = LumoActivityAttributes.ContentState(
            status: "正在思考",
            round: 0,
            model: model,
            startedAt: Date())

        do {
            current = try Activity.request(
                attributes: attr,
                content: .init(state: state, staleDate: nil),
                pushType: nil)
        } catch {
            current = nil
        }
    }

    static func update(status: String, round: Int, model: String) {
        guard let a = current else { return }
        let state = LumoActivityAttributes.ContentState(
            status: status, round: round, model: model, startedAt: Date())
        Task {
            await a.update(.init(state: state, staleDate: nil))
        }
    }

    static func end() {
        guard let a = current else { return }
        current = nil
        Task {
            await a.end(nil, dismissalPolicy: .immediate)
        }
    }
}

#endif
