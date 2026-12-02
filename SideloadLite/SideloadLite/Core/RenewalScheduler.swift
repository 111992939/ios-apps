import Foundation
import BackgroundTasks
import UIKit

/// 7 天续签调度
///
/// iOS 无法保证定时唤醒，因此采用三层兜底：
/// 1. BGAppRefreshTask —— 系统给机会时后台续签（到期前 2 天起）
/// 2. 前台检查 —— 每次回到 App 立即检查并续签
/// 3. 本地通知 —— 到期前 24 小时提醒用户手动打开
enum RenewalScheduler {
    static let taskID = "com.yourname.sideloadlite.renew"
    /// 免费开发者证书有效期为 7 天
    static let lifetime: TimeInterval = 7 * 86400

    // MARK: 注册

    static func register() {
        BGTaskScheduler.shared.register(
            forTaskWithIdentifier: taskID,
            using: nil) { task in
            guard let t = task as? BGAppRefreshTask else { return }
            handle(t)
        }
    }

    // MARK: 安排

    /// 依据最早的过期时间安排下一次后台尝试
    @MainActor
    static func scheduleNext() {
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: taskID)

        let store = SideloadStore.shared
        let renewables = store.apps.filter { $0.autoRenew }
        guard let earliest = renewables.min(by: { $0.expiresAt < $1.expiresAt })
        else { return }

        let req = BGAppRefreshTaskRequest(identifier: taskID)
        // 到期前 2 天开始尝试
        let begin = earliest.expiresAt.addingTimeInterval(-2 * 86400)
        req.earliestBeginDate = max(begin, Date().addingTimeInterval(3600))

        do {
            try BGTaskScheduler.shared.submit(req)
            store.log(.info, "已安排后台续签，最早 \(fmt(req.earliestBeginDate))")
        } catch {
            store.log(.warn, "后台任务安排失败：\(error.localizedDescription)")
        }
    }

    // MARK: 后台执行

    private static func handle(_ task: BGAppRefreshTask) {
        // 先续上下一轮
        Task { @MainActor in
            scheduleNext()
        }

        let work = Task { @MainActor in
            let store = SideloadStore.shared
            store.log(.info, "后台续签开始")
            await store.renewAllExpiring()
            task.setTaskCompleted(success: true)
        }

        task.expirationHandler = {
            work.cancel()
            Task { @MainActor in
                SideloadStore.shared.log(.warn, "后台时间用尽，已中断")
            }
        }
    }

    // MARK: 前台检查

    /// App 回到前台时调用
    @MainActor
    static func checkOnForeground() async {
        let store = SideloadStore.shared
        store.scheduleNotifications()
        scheduleNext()

        let due = store.apps.filter { $0.autoRenew && ($0.isExpiringSoon || $0.isExpired) }
        guard !due.isEmpty else { return }
        store.log(.info, "检测到 \(due.count) 个 App 需要续签")
        await store.renewAllExpiring()
    }

    // MARK: 剩余时间文案

    static func remainingText(_ app: SignedApp) -> String {
        if app.isExpired { return "已过期" }
        let d = Int(app.remaining / 86400)
        let h = Int(app.remaining.truncatingRemainder(dividingBy: 86400) / 3600)
        if d > 0 { return "\(d) 天 \(h) 小时" }
        let m = Int(app.remaining.truncatingRemainder(dividingBy: 3600) / 60)
        return "\(h) 小时 \(m) 分"
    }

    private static func fmt(_ d: Date?) -> String {
        guard let d = d else { return "?" }
        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm"
        return f.string(from: d)
    }
}
