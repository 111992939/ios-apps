import Foundation
import SwiftUI
import UIKit
import UserNotifications

@MainActor
final class SideloadStore: ObservableObject {
    static let shared = SideloadStore()

    @Published var apps: [SignedApp] = []
    @Published var profiles: [SigningProfile] = []
    @Published var config = BackendConfig()
    @Published var logs: [LogEntry] = []
    @Published var busy = false
    @Published var status = ""

    private let fm = FileManager.default

    let root: URL = {
        let d = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        for sub in ["ipa", "signed", "profiles"] {
            try? FileManager.default.createDirectory(
                at: d.appendingPathComponent(sub), withIntermediateDirectories: true)
        }
        return d
    }()

    var ipoDir: URL { root.appendingPathComponent("ipa") }
    var signedDir: URL { root.appendingPathComponent("signed") }
    var profileDir: URL { root.appendingPathComponent("profiles") }

    init() {
        load()
        Task { await requestNotificationPermission() }
    }

    // MARK: 日志

    func log(_ level: LogEntry.Level, _ text: String) {
        logs.insert(LogEntry(level: level, text: text), at: 0)
        if logs.count > 500 { logs.removeLast(200) }
    }

    // MARK: 持久化

    private var appsFile: URL { root.appendingPathComponent("apps.json") }
    private var profilesFile: URL { root.appendingPathComponent("profiles.json") }
    private var configFile: URL { root.appendingPathComponent("config.json") }

    func load() {
        let dec = JSONDecoder()
        if let d = try? Data(contentsOf: appsFile),
           let v = try? dec.decode([SignedApp].self, from: d) { apps = v }
        if let d = try? Data(contentsOf: profilesFile),
           let v = try? dec.decode([SigningProfile].self, from: d) { profiles = v }
        if let d = try? Data(contentsOf: configFile),
           let v = try? dec.decode(BackendConfig.self, from: d) { config = v }
    }

    func save() {
        let enc = JSONEncoder()
        enc.outputFormatting = .prettyPrinted
        if let d = try? enc.encode(apps) { try? d.write(to: appsFile) }
        if let d = try? enc.encode(profiles) { try? d.write(to: profilesFile) }
        if let d = try? enc.encode(config) { try? d.write(to: configFile) }
    }

    // MARK: 导入 IPA

    /// 把外部 IPA 复制进沙盒并解析
    func importIPA(from url: URL) throws -> (IPAInfo, URL) {
        let name = url.lastPathComponent
        let dst = ipoDir.appendingPathComponent(name)
        if fm.fileExists(atPath: dst.path) { try? fm.removeItem(at: dst) }
        try fm.copyItem(at: url, to: dst)

        let info = try IPAParser.parse(url: dst)
        log(.info, "导入 \(info.name) \(info.version) (\(info.bundleID))")
        return (info, dst)
    }

    // MARK: 导入到库（不安装）

    func addToLibrary(info: IPAInfo, url: URL) {
        if apps.contains(where: { $0.bundleID == info.bundleID }) {
            log(.info, "\(info.name) 已在列表中，点条目可直接安装")
            return
        }
        let icon = saveIcon(info.iconData, bundleID: info.bundleID)
        apps.append(SignedApp(
            name: info.name,
            bundleID: info.bundleID,
            version: info.version,
            ipaPath: relative(url),
            iconFile: icon,
            signedAt: Date(),
            expiresAt: Date(),
            autoRenew: false,
            installed: false))
        save()
        log(.success, "已导入 \(info.name) \(info.version)，点它即可安装")
    }

    // MARK: 签名 + 安装

    func signAndInstall(ipaURL: URL, info: IPAInfo,
                        bundleIDOverride: String? = nil,
                        autoRenew: Bool? = nil) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }

        do {
            let backend = BackendFactory.make(config)
            let data = try Data(contentsOf: ipaURL)

            status = "签名中…"
            let res = try await backend.sign(
                ipa: data, fileName: ipaURL.lastPathComponent,
                bundleID: bundleIDOverride,
                profile: profiles.first) { [weak self] s in
                    Task { @MainActor in self?.status = s }
                }

            log(.success, "签名完成")

            var installedInfo = info
            if let b = res.signedBundleID { installedInfo.bundleID = b }
            if let b = bundleIDOverride { installedInfo.bundleID = b }

            // 安装
            status = "安装中…"
            if let manifest = res.manifestURL {
                try await Installer.installRemote(manifestURL: manifest)
                log(.info, "已交给系统安装（远程清单）")
            } else if let d = res.ipaData {
                let signedURL = signedDir.appendingPathComponent(
                    "\(installedInfo.bundleID)_\(Int(Date().timeIntervalSince1970)).ipa")
                try d.write(to: signedURL)
                try await Installer.installLocal(
                    ipaURL: signedURL, info: installedInfo,
                    iconData: info.iconData)
                log(.info, "已交给系统安装（本地 OTA）")
            } else if let remote = res.ipaURL,
                      let u = URL(string: remote) {
                let (tmp, _) = try await URLSession.shared.download(from: u)
                let signedURL = signedDir.appendingPathComponent("signed.ipa")
                try? fm.removeItem(at: signedURL)
                try fm.copyItem(at: tmp, to: signedURL)
                try await Installer.installLocal(
                    ipaURL: signedURL, info: installedInfo,
                    iconData: info.iconData)
            } else {
                throw SideloadError.backend("签名服务没有返回 IPA 或清单")
            }

            // 记录
            let now = Date()
            let iconName = saveIcon(info.iconData, bundleID: installedInfo.bundleID)
            if let i = apps.firstIndex(where: { $0.bundleID == installedInfo.bundleID }) {
                apps[i].signedAt = now
                apps[i].expiresAt = now.addingTimeInterval(7 * 86400)
                apps[i].version = installedInfo.version
                apps[i].lastError = nil
                apps[i].iconFile = iconName ?? apps[i].iconFile
            } else {
                apps.append(SignedApp(
                    name: installedInfo.name,
                    bundleID: installedInfo.bundleID,
                    version: installedInfo.version,
                    ipaPath: relative(ipaURL),
                    iconFile: iconName,
                    signedAt: now,
                    expiresAt: now.addingTimeInterval(7 * 86400),
                    autoRenew: autoRenew ?? config.autoRenewDefault))
            }
            save()
            scheduleNotifications()
            status = ""
            log(.success, "\(installedInfo.name) 安装完成，7 天后过期")

        } catch {
            status = ""
            log(.error, error.localizedDescription)
            if let i = apps.firstIndex(where: { $0.bundleID == info.bundleID }) {
                apps[i].lastError = error.localizedDescription
                apps[i].lastAttempt = Date()
                save()
            }
        }
    }

    // MARK: 续签

    func renew(_ app: SignedApp) async {
        guard !busy else { return }
        let ipa = root.appendingPathComponent(app.ipaPath)
        guard fm.fileExists(atPath: ipa.path) else {
            markError(app.id, "原始 IPA 已丢失，请重新导入")
            return
        }
        do {
            let info = try IPAParser.parse(url: ipa)
            await signAndInstall(ipaURL: ipa, info: info,
                                 bundleIDOverride: app.bundleID)
        } catch {
            markError(app.id, error.localizedDescription)
        }
    }

    func renewAllExpiring() async {
        let due = apps.filter { $0.autoRenew && ($0.isExpiringSoon || $0.isExpired) }
        for a in due {
            log(.info, "自动续签 \(a.name)（剩 \(a.daysLeft) 天）")
            await renew(a)
        }
    }

    private func markError(_ id: UUID, _ msg: String) {
        if let i = apps.firstIndex(where: { $0.id == id }) {
            apps[i].lastError = msg
            apps[i].lastAttempt = Date()
            save()
        }
        log(.error, msg)
    }

    // MARK: 删除

    func remove(_ app: SignedApp) {
        apps.removeAll { $0.id == app.id }
        save()
        log(.info, "从列表移除 \(app.name)（不会卸载设备上的 App）")
    }

    // MARK: 证书

    func addProfile(p12: Data?, provision: Data?, name: String) throws {
        var p12Path = "", provPath = ""
        if let p = p12 {
            let u = profileDir.appendingPathComponent("\(UUID().uuidString).p12")
            try p.write(to: u)
            p12Path = u.lastPathComponent
        }
        if let pv = provision {
            let u = profileDir.appendingPathComponent("\(UUID().uuidString).mobileprovision")
            try pv.write(to: u)
            provPath = u.lastPathComponent
        }
        var team = "", expiry: Date?
        if let pv = provision, let parsed = IPAParser.parseProvision(pv) {
            team = parsed.team
            expiry = parsed.expiry
        }

        // 如果已有「只有一半」的配置，就合并，而不是新增一条
        var merged = false
        if p12 != nil {
            if let i = profiles.lastIndex(where: {
                $0.p12Path.isEmpty && !$0.provisionPath.isEmpty
            }) {
                profiles[i].p12Path = p12Path
                if !name.isEmpty { profiles[i].name = name }
                merged = true
            }
        } else if provision != nil {
            if let i = profiles.lastIndex(where: {
                !$0.p12Path.isEmpty && $0.provisionPath.isEmpty
            }) {
                profiles[i].provisionPath = provPath
                profiles[i].teamID = team
                profiles[i].expiresAt = expiry
                if !name.isEmpty { profiles[i].name = name }
                merged = true
            }
        }

        if !merged {
            profiles.append(SigningProfile(name: name, p12Path: p12Path,
                                           provisionPath: provPath,
                                           teamID: team, expiresAt: expiry))
        }

        save()
        let what = p12 != nil ? "p12" : (provision != nil ? "描述文件" : "配置")
        log(.success, "已导入\(what)：\(name)（team: \(team.isEmpty ? "?" : team)）")
    }

    // MARK: 图标

    private func saveIcon(_ data: Data?, bundleID: String) -> String? {
        guard let d = data else { return nil }
        let name = "\(bundleID).png"
        let u = root.appendingPathComponent("icons", isDirectory: true)
        try? fm.createDirectory(at: u, withIntermediateDirectories: true)
        try? d.write(to: u.appendingPathComponent(name))
        return name
    }

    func iconURL(_ name: String?) -> URL? {
        guard let n = name else { return nil }
        return root.appendingPathComponent("icons").appendingPathComponent(n)
    }

    private func relative(_ u: URL) -> String {
        u.path.replacingOccurrences(of: root.path + "/", with: "")
    }

    // MARK: 通知

    func requestNotificationPermission() async {
        _ = try? await UNUserNotificationCenter.current()
            .requestAuthorization(options: [.alert, .sound, .badge])
    }

    /// 为每个 App 安排"到期前 24 小时"提醒
    func scheduleNotifications() {
        let c = UNUserNotificationCenter.current()
        c.removeAllPendingNotificationRequests()
        for a in apps {
            guard a.autoRenew else { continue }
            let fire = a.expiresAt.addingTimeInterval(-24 * 3600)
            guard fire > Date() else { continue }
            let content = UNMutableNotificationContent()
            content.title = "\(a.name) 即将过期"
            content.body = "还剩 \(a.daysLeft) 天，打开 SideloadLite 续签。"
            content.sound = .default
            let comp = Calendar.current.dateComponents(
                [.year, .month, .day, .hour, .minute], from: fire)
            let trigger = UNCalendarNotificationTrigger(
                dateMatching: comp, repeats: false)
            c.add(UNNotificationRequest(identifier: "expire-\(a.id.uuidString)",
                                        content: content, trigger: trigger))
        }
    }
}
