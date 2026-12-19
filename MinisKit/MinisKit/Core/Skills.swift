import Foundation

/// 技能：可复用的提示词包。每个技能一个目录，含 SKILL.md
struct Skill: Identifiable {
    var id: String { name }
    let name: String
    let desc: String
    let body: String
}

@MainActor
final class SkillStore: ObservableObject {
    static let shared = SkillStore()

    @Published var skills: [Skill] = []

    let dir: URL = {
        let d = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("skills", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }()

    init() {
        seedIfEmpty()
        seedExtra()
        reload()
    }

    func reload() {
        var out: [Skill] = []
        guard let subs = try? FileManager.default.contentsOfDirectory(
            at: dir, includingPropertiesForKeys: [.isDirectoryKey]) else {
            skills = []; return
        }
        for s in subs {
            let md = s.appendingPathComponent("SKILL.md")
            guard FileManager.default.fileExists(atPath: md.path),
                  let raw = try? String(contentsOf: md, encoding: .utf8) else { continue }
            let (meta, body) = Self.splitFrontMatter(raw)
            out.append(Skill(name: meta["name"] ?? s.lastPathComponent,
                             desc: meta["description"] ?? "",
                             body: body))
        }
        skills = out.sorted { $0.name < $1.name }
    }

    func skill(named n: String) -> Skill? {
        skills.first { $0.name.caseInsensitiveCompare(n) == .orderedSame }
    }

    // MARK: 写入 / 导入 / 删除

    /// 写入或覆盖一个技能（AI 的 skill_write 也走这里）
    @discardableResult
    func save(name: String, desc: String, body: String) -> String {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
        guard !clean.isEmpty else { return "error: 技能名不能为空" }

        let d = dir.appendingPathComponent(clean, isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)

        let oneLine = desc.replacingOccurrences(of: "\n", with: " ")
        let md = "---\nname: \(clean)\ndescription: \(oneLine)\n---\n\n\(body)"
        do {
            try md.write(to: d.appendingPathComponent("SKILL.md"),
                         atomically: true, encoding: .utf8)
            reload()
            return "已保存技能「\(clean)」，正文 \(body.count) 字"
        } catch {
            return "error: \(error.localizedDescription)"
        }
    }

    /// 从 .md 文件导入
    func importFile(_ url: URL) -> String {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        guard let raw = try? String(contentsOf: url, encoding: .utf8) else {
            return "读不到这个文件"
        }
        let (meta, body) = Self.splitFrontMatter(raw)
        let name = meta["name"] ?? url.deletingPathExtension().lastPathComponent
        let desc = meta["description"] ?? ""
        let res = save(name: name, desc: desc, body: body)
        return res.hasPrefix("error") ? res : "已导入技能「\(name)」"
    }

    func delete(_ name: String) {
        let d = dir.appendingPathComponent(name, isDirectory: true)
        try? FileManager.default.removeItem(at: d)
        reload()
    }

    static func splitFrontMatter(_ raw: String) -> ([String: String], String) {
        var meta: [String: String] = [:]
        guard raw.hasPrefix("---") else { return (meta, raw) }
        let parts = raw.components(separatedBy: "\n---")
        guard parts.count >= 2 else { return (meta, raw) }
        let head = parts[0].replacingOccurrences(of: "---", with: "")
        for line in head.components(separatedBy: "\n") {
            let kv = line.split(separator: ":", maxSplits: 1)
            if kv.count == 2 {
                meta[kv[0].trimmingCharacters(in: .whitespaces)] =
                    kv[1].trimmingCharacters(in: .whitespaces)
            }
        }
        var body = parts[1]
        if body.hasPrefix("-") { body = String(body.dropFirst()) }
        return (meta, body.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// 写一个内置技能到 skills/ 目录（已存在则跳过）
    private func writeSkill(_ name: String, desc: String, body: String) {
        let d = dir.appendingPathComponent(name, isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        let f = d.appendingPathComponent("SKILL.md")
        guard !FileManager.default.fileExists(atPath: f.path) else { return }
        let text = """
        ---
        name: \(name)
        description: \(desc)
        ---

        \(body)
        """
        try? text.write(to: f, atomically: true, encoding: .utf8)
    }

    /// 新增的内置技能（老用户也会补上）
    private func seedExtra() {
        writeSkill("改界面", desc: "修改 Lumo 的对话界面（创造模式 HTML/CSS）", body: """
        用户想改 Lumo 对话界面外观（颜色、字体、布局、气泡样式）时用这个技能。

        页面源码在 creative/index.html（沙盒里，AI 可直接读写）：
        1. fs_read creative/index.html 看当前内容
        2. 按需求改（CSS 变量：--user-bg、--ai-bg、--bg、--radius、--font 等）
        3. fs_write creative/index.html 写回完整新内容
        4. 告诉用户：回「设置 → 开发者选项 → 创造模式」看效果
        5. 改坏了可用 backup/ 里最新的备份恢复（fs_list creative/backup/）

        注意：不要删除 window.webkit.messageHandlers.creative 的 postMessage 调用，
        那是和 App 通信的桥（发送消息、ready 通知）。
        """)
    }

    private func seedIfEmpty() {
        let fm = FileManager.default
        let subs = (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        guard subs.isEmpty else { return }

        let demo = """
        ---
        name: web-page
        description: 生成一个完整的响应式网页并存到 work/
        ---

        # 生成网页

        1. 用 fs_write 写入 `work/<名字>.html`
        2. 所有样式内联在 `<style>` 里，不引外部资源
        3. 移动端优先，viewport 设为 `width=device-width, initial-scale=1`
        4. 写完后用 open_url 打开该文件预览
        """
        let d = dir.appendingPathComponent("web-page", isDirectory: true)
        try? fm.createDirectory(at: d, withIntermediateDirectories: true)
        try? demo.write(to: d.appendingPathComponent("SKILL.md"),
                        atomically: true, encoding: .utf8)
    }
}

extension ToolRunner {
    static let skillSpecs: [ToolSpec] = [
        ToolSpec(name: "skill_list",
                 description: "列出已安装的技能。技能是预置的提示词包，用于特定类型任务。",
                 parameters: [:], required: []),

        ToolSpec(name: "skill_read",
                 description: "读取某个技能的完整指令，然后按它执行任务。",
                 parameters: ["name": ["type": "string", "description": "技能名"]],
                 required: ["name"]),

        ToolSpec(name: "skill_write",
                 description: "创建或更新一个技能，保存到本机。当你发现某类任务会反复出现、或用户说「记住这个做法」时用它固化下来。写完后下次用 skill_read 就能取回。",
                 parameters: ["name": ["type": "string", "description": "技能名，英文短横线，如 web-page"],
                              "description": ["type": "string", "description": "一句话说明"],
                              "body": ["type": "string", "description": "技能正文（Markdown 指令）"]],
                 required: ["name", "body"])
    ]
}
