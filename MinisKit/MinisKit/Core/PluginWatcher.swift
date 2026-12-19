import Foundation
import Combine

/// 监听 Documents/plugins 变化：在「文件」App 里改了 JSON，回到 App 自动生效
@MainActor
final class PluginWatcher {
    static let shared = PluginWatcher()

    private var timer: Timer?
    private var lastSig: String = ""
    private var lastConfig: String = ""

    func start() {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { _ in
            Task { @MainActor in self.check() }
        }
        check()
    }

    /// 立刻检查一次（回前台时也调）
    func check() {
        let dir = PluginStore.shared.dir
        let fm = FileManager.default

        let names = ((try? fm.contentsOfDirectory(atPath: dir.path)) ?? [])
            .filter { $0.hasSuffix(".json") }
            .sorted()

        var parts: [String] = names
        for n in names {
            let u = dir.appendingPathComponent(n)
            let m = (try? fm.attributesOfItem(atPath: u.path))?[.modificationDate] as? Date
            parts.append("\(m?.timeIntervalSince1970 ?? 0)")
        }
        let sig = parts.joined(separator: "|")
        if sig == lastSig { return }
        lastSig = sig

        PluginStore.shared.load()
        applyConfigIfNeeded(dir)
        CreativeSession.shared.checkFiles()
    }

    /// 读 lumo.config.json，按字段改偏好
    private func applyConfigIfNeeded(_ dir: URL) {
        let u = dir.appendingPathComponent("lumo.config.json")
        guard let d = try? Data(contentsOf: u),
              let raw = String(data: d, encoding: .utf8),
              raw != lastConfig,
              let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any]
        else { return }

        lastConfig = raw
        let ud = UserDefaults.standard

        if let theme = obj["theme"] as? String, AppTheme(rawValue: theme) != nil {
            ud.set(theme, forKey: "pref.theme")
            DispatchQueue.main.async {
                ThemeStore.shared.theme = AppTheme(rawValue: theme) ?? .standard
            }
        }
        if let font = obj["chatFont"] as? Double {
            ud.set(min(max(font, 12), 24), forKey: "pref.chatFont")
        }
        if let stream = obj["streaming"] as? Bool {
            ud.set(stream, forKey: "pref.streaming")
        }
        if let live = obj["liveStyle"] as? String {
            ud.set(live, forKey: "pref.liveStyle")
            DispatchQueue.main.async { Wallpaper.shared.style = live }
        }
        if let prompt = obj["systemPrompt"] as? String {
            ud.set(prompt, forKey: "dev.systemOverride")
        }
    }

    /// 写一个示例配置，方便用户照着改
    func seedConfigIfNeeded() {
        let u = PluginStore.shared.dir.appendingPathComponent("lumo.config.json")
        guard !FileManager.default.fileExists(atPath: u.path) else { return }
        let sample = """
        {
          "_说明": "改这个文件可以在「文件」App 里直接调 App 行为，保存后回到 Lumo 自动生效",
          "_theme": "可选：standard / win95 / winxp / linux / macos / material",
          "_chatFont": "聊天字号 12-24",
          "_streaming": "true 流式 / false 非流式",
          "_liveStyle": "动态壁纸：none / aurora / bubbles / stars / custom",
          "_systemPrompt": "覆盖系统提示词"
        }
        """
        try? sample.write(to: u, atomically: true, encoding: .utf8)
    }
}
