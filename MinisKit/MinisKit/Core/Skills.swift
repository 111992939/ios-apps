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
        4. 写完后告诉用户去「代码」页点预览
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
                 required: ["name"])
    ]
}
