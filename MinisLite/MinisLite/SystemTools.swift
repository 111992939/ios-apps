import Foundation
import EventKit
import UserNotifications
import Vision
import CoreLocation
import UIKit

/// iOS 系统能力：日历 / 提醒 / 通知 / OCR / 定位
final class SystemTools: NSObject {
    static let shared = SystemTools()

    private let ek = EKEventStore()
    private let loc = Locator()

    // MARK: 授权

    func ensureEvents() async -> Bool {
        if #available(iOS 17.0, *) {
            return (try? await ek.requestFullAccessToEvents()) ?? false
        }
        return await withCheckedContinuation { c in
            ek.requestAccess(to: .event) { ok, _ in c.resume(returning: ok) }
        }
    }

    func ensureReminders() async -> Bool {
        if #available(iOS 17.0, *) {
            return (try? await ek.requestFullAccessToReminders()) ?? false
        }
        return await withCheckedContinuation { c in
            ek.requestAccess(to: .reminder) { ok, _ in c.resume(returning: ok) }
        }
    }

    // MARK: 日历

    func calendarList(days: Int = 7) async -> String {
        guard await ensureEvents() else { return "error: 未获得日历权限" }
        let now = Date()
        guard let end = Calendar.current.date(byAdding: .day, value: days, to: now) else {
            return "error: 日期计算失败"
        }
        let p = ek.predicateForEvents(withStart: now, end: end, calendars: nil)
        let events = ek.events(matching: p)
        guard !events.isEmpty else { return "未来 \(days) 天没有日程" }

        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm"
        return events.prefix(60).map {
            "\(f.string(from: $0.startDate))  \($0.title ?? "(无标题)")"
        }.joined(separator: "\n")
    }

    func addEvent(title: String, start: Date, minutes: Int = 60) async -> String {
        guard await ensureEvents() else { return "error: 未获得日历权限" }
        let e = EKEvent(eventStore: ek)
        e.title = title
        e.startDate = start
        e.endDate = start.addingTimeInterval(Double(minutes) * 60)
        e.calendar = ek.defaultCalendarForNewEvents
        do {
            try ek.save(e, span: .thisEvent)
            let f = DateFormatter(); f.dateFormat = "MM-dd HH:mm"
            return "已添加日程：\(title) @ \(f.string(from: start))"
        } catch {
            return "error: \(error.localizedDescription)"
        }
    }

    // MARK: 提醒

    func reminderList() async -> String {
        guard await ensureReminders() else { return "error: 未获得提醒权限" }
        let p = ek.predicateForReminders(in: nil)
        let items: [EKReminder] = await withCheckedContinuation { c in
            ek.fetchReminders(matching: p) { c.resume(returning: $0 ?? []) }
        }
        let open = items.filter { !$0.isCompleted }
        guard !open.isEmpty else { return "没有未完成的提醒" }
        return open.prefix(60).map { "☐ \($0.title ?? "(无标题)")" }.joined(separator: "\n")
    }

    func addReminder(title: String, due: Date?) async -> String {
        guard await ensureReminders() else { return "error: 未获得提醒权限" }
        let r = EKReminder(eventStore: ek)
        r.title = title
        r.calendar = ek.defaultCalendarForNewReminders()
        if let d = due {
            r.dueDateComponents = Calendar.current.dateComponents(
                [.year, .month, .day, .hour, .minute], from: d)
        }
        do {
            try ek.save(r, commit: true)
            return "已添加提醒：\(title)"
        } catch {
            return "error: \(error.localizedDescription)"
        }
    }

    // MARK: 通知

    func notify(title: String, body: String, seconds: Double = 3) async -> String {
        let c = UNUserNotificationCenter.current()
        let granted = (try? await c.requestAuthorization(options: [.alert, .sound])) ?? false
        guard granted else { return "error: 未获得通知权限" }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(
            timeInterval: max(1, seconds), repeats: false)
        let req = UNNotificationRequest(identifier: UUID().uuidString,
                                        content: content, trigger: trigger)
        do {
            try await c.add(req)
            return "已安排通知（\(Int(seconds))s 后）"
        } catch {
            return "error: \(error.localizedDescription)"
        }
    }

    // MARK: OCR

    func ocr(path: String) async -> String {
        let url = path.hasPrefix("/")
            ? URL(fileURLWithPath: path)
            : ToolRunnerWorkRoot.url.appendingPathComponent(path)
        guard let img = UIImage(contentsOfFile: url.path),
              let cg = img.cgImage else { return "error: 无法读取图片 \(path)" }

        return await withCheckedContinuation { c in
            let req = VNRecognizeTextRequest { r, err in
                if let err = err {
                    c.resume(returning: "error: \(err.localizedDescription)"); return
                }
                let obs = (r.results as? [VNRecognizedTextObservation]) ?? []
                let lines = obs.compactMap { $0.topCandidates(1).first?.string }
                c.resume(returning: lines.isEmpty ? "(未识别到文字)"
                                                  : lines.joined(separator: "\n"))
            }
            req.recognitionLanguages = ["zh-Hans", "en-US"]
            req.recognitionLevel = .accurate
            let h = VNImageRequestHandler(cgImage: cg, options: [:])
            DispatchQueue.global(qos: .userInitiated).async {
                try? h.perform([req])
            }
        }
    }

    // MARK: 定位

    func location() async -> String {
        guard let r = await loc.once() else { return "error: 定位失败或未授权" }
        return String(format: "%.5f, %.5f",
                      r.coordinate.latitude, r.coordinate.longitude)
    }
}

// MARK: - 系统能力工具声明

extension ToolRunner {
    static let systemSpecs: [ToolSpec] = [
        ToolSpec(name: "calendar_list",
                 description: "列出未来 N 天的日历日程。",
                 parameters: ["days": ["type": "integer", "description": "天数，默认 7"]],
                 required: []),

        ToolSpec(name: "calendar_add",
                 description: "新建日程。",
                 parameters: [
                    "title": ["type": "string"],
                    "start": ["type": "string", "description": "格式 yyyy-MM-dd HH:mm"],
                    "minutes": ["type": "integer", "description": "时长分钟，默认 60"]
                 ],
                 required: ["title", "start"]),

        ToolSpec(name: "reminder_list",
                 description: "列出未完成的提醒事项。",
                 parameters: [:], required: []),

        ToolSpec(name: "reminder_add",
                 description: "新建提醒事项。",
                 parameters: [
                    "title": ["type": "string"],
                    "due": ["type": "string", "description": "可选，yyyy-MM-dd HH:mm"]
                 ],
                 required: ["title"]),

        ToolSpec(name: "notify",
                 description: "发送本地通知。",
                 parameters: [
                    "title": ["type": "string"],
                    "body": ["type": "string"],
                    "seconds": ["type": "number", "description": "延迟秒数，默认 3"]
                 ],
                 required: ["title", "body"]),

        ToolSpec(name: "ocr",
                 description: "识别图片中的文字（支持中英文）。",
                 parameters: ["path": ["type": "string", "description": "图片路径"]],
                 required: ["path"]),

        ToolSpec(name: "location",
                 description: "获取当前经纬度。",
                 parameters: [:], required: [])
    ]

    /// 解析 "yyyy-MM-dd HH:mm"
    static func parseDate(_ s: String) -> Date? {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm"
        f.locale = Locale(identifier: "en_US_POSIX")
        if let d = f.date(from: s) { return d }
        f.dateFormat = "yyyy-MM-dd"
        return f.date(from: s)
    }
}

// MARK: - 接收者

final class SystemToolsReceiver {
}


final class Locator: NSObject, CLLocationManagerDelegate {
    private let m = CLLocationManager()
    private var waiter: CheckedContinuation<CLLocation?, Never>?

    override init() {
        super.init()
        m.delegate = self
        m.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }

    func once() async -> CLLocation? {
        m.requestWhenInUseAuthorization()
        return await withCheckedContinuation { c in
            waiter = c
            m.requestLocation()
            DispatchQueue.main.asyncAfter(deadline: .now() + 12) { [weak self] in
                self?.finish(nil)
            }
        }
    }

    private func finish(_ l: CLLocation?) {
        waiter?.resume(returning: l)
        waiter = nil
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locs: [CLLocation]) {
        finish(locs.last)
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        finish(nil)
    }
}
