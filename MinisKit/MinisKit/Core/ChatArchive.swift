import Foundation

/// 对话备份：导出为 JSON，可从文件恢复
struct ChatArchive: Codable {
    var version: Int = 1
    var exportedAt: Date = Date()
    var app: String = "Lumo"
    var conversations: [Conversation] = []
}

@MainActor
enum ChatArchiveStore {

    static var folder: URL {
        let d = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let f = d.appendingPathComponent("backup", isDirectory: true)
        try? FileManager.default.createDirectory(at: f, withIntermediateDirectories: true)
        return f
    }

    /// 导出全部对话，返回文件地址
    static func export() -> URL? {
        let st = AppState.shared
        st.saveCurrentMessages()

        let a = ChatArchive(conversations: st.conversations)
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        enc.outputFormatting = [.prettyPrinted, .withoutEscapingSlashes]
        guard let d = try? enc.encode(a) else { return nil }

        let f = DateFormatter()
        f.dateFormat = "yyyyMMdd-HHmm"
        let u = folder.appendingPathComponent("Lumo-\(f.string(from: Date())).json")
        do {
            try d.write(to: u, options: .atomic)
            return u
        } catch {
            return nil
        }
    }

    /// 从文件导入，返回结果说明
    static func importFile(_ url: URL) -> String {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        guard let d = try? Data(contentsOf: url) else {
            return "读不到这个文件"
        }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601

        guard let a = try? dec.decode(ChatArchive.self, from: d) else {
            return "不是 Lumo 的备份文件"
        }
        guard !a.conversations.isEmpty else {
            return "备份里没有对话"
        }

        let st = AppState.shared
        st.saveCurrentMessages()

        var added = 0
        for var c in a.conversations {
            // 换新 id，避免和现有对话撞车
            c.id = UUID()
            st.conversations.insert(c, at: 0)
            added += 1
        }
        st.saveConversations()
        return "导入 \(added) 个对话，共 \(a.conversations.reduce(0) { $0 + $1.messages.count }) 条消息"
    }

    /// 单条对话导出成 Markdown
    static func exportMarkdown(_ c: Conversation) -> URL? {
        var out = "# \(c.title)\n\n"
        for m in c.messages {
            let who = m.role == .user ? "**你**" : (m.role == .tool ? "_工具_" : "**Lumo**")
            let body = m.text.isEmpty ? "（空）" : m.text
            out += "\(who)\n\n\(body)\n\n"
        }
        let f = DateFormatter()
        f.dateFormat = "yyyyMMdd-HHmm"
        let safe = c.title.replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
        let u = folder.appendingPathComponent("\(safe)-\(f.string(from: Date())).md")
        do {
            try out.write(to: u, atomically: true, encoding: .utf8)
            return u
        } catch {
            return nil
        }
    }

    /// 已有备份列表
    static func listBackups() -> [URL] {
        let items = (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.fileSizeKey],
            options: [.skipsHiddenFiles])) ?? []
        return items.filter { $0.pathExtension.lowercased() == "json" }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
    }

    static func sizeText(_ u: URL) -> String {
        let s = (try? u.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
        return s > 1024 * 1024
            ? String(format: "%.1f MB", Double(s) / 1048576)
            : "\(max(1, s / 1024)) KB"
    }
}
