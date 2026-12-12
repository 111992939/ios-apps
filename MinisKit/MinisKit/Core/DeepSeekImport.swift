import Foundation

/// 导入 DeepSeek 官方 App 导出的数据包（deepseek_data-*.zip）
@MainActor
enum DeepSeekImport {

    struct Session: Codable {
        var title: String
        var updated: String?
        var messages: [Msg]
    }

    struct Msg: Codable {
        var role: String
        var text: String
        var think: String
    }

    struct Payload: Codable {
        var count: Int
        var sessions: [Session]
    }

    /// 解压 + 解析，返回会话列表；失败返回 nil 并给出原因
    static func parse(zipData: Data) async -> (Payload?, String) {
        let b64 = zipData.base64EncodedString()

        let script = """
        import zipfile, json, io, base64

        raw = base64.b64decode(zip_b64)
        z = zipfile.ZipFile(io.BytesIO(raw))
        names = set(z.namelist())

        def read_json(name):
            try:
                return json.loads(z.read(name))
            except Exception:
                return None

        idx = read_json('chat_session_index.json') or []

        out = []
        for item in idx:
            sid = item.get('id')
            fn = 'chat_sessions/%s.json' % sid
            if fn not in names:
                continue
            d = read_json(fn)
            if not d:
                continue

            msgs = []
            for m in d.get('messages') or []:
                role = (m.get('role') or '').upper()
                text = ''
                think = ''
                for f in (m.get('fragments') or []):
                    t = f.get('type')
                    c = f.get('content') or ''
                    if t in ('REQUEST', 'RESPONSE'):
                        text += c
                    elif t in ('THINKING', 'REASONING'):
                        think += c
                if not text.strip():
                    continue
                msgs.append({
                    'role': 'user' if role == 'USER' else 'assistant',
                    'text': text[:8000],
                    'think': think[:4000],
                })

            if not msgs:
                continue

            out.append({
                'title': str(d.get('title') or item.get('title') or '未命名')[:60],
                'updated': d.get('updated_at') or item.get('updated_at') or '',
                'messages': msgs,
            })

        print(json.dumps({'count': len(out), 'sessions': out}, ensure_ascii=False))
        """

        // 数据通过全局变量注入，避免拼进超长脚本
        _ = await PythonRunner.shared.run("zip_b64 = ''")
        let ok = await PythonRunner.shared.run(
            "zip_b64 = \(jsString(b64))")
        if ok.hasPrefix("error") {
            return (nil, "传数据失败：\(ok.prefix(120))")
        }

        let out = await PythonRunner.shared.run(script)
        if out.hasPrefix("error") {
            return (nil, out)
        }

        // Python 可能把 print 内容混在输出里，取最后一行 JSON
        guard let line = out.split(separator: "\n").last(where: { $0.hasPrefix("{") }),
              let data = String(line).data(using: .utf8),
              let payload = try? JSONDecoder().decode(Payload.self, from: data)
        else {
            return (nil, "解析失败，确认是 DeepSeek 导出的 zip")
        }
        return (payload, "")
    }

    /// 写进 AppState
    @discardableResult
    static func save(_ payload: Payload) -> (added: Int, msgs: Int) {
        let st = AppState.shared
        var added = 0
        var total = 0

        for s in payload.sessions {
            var c = Conversation()
            c.title = s.title.isEmpty ? "DeepSeek 对话" : s.title
            c.messages = s.messages.map { m in
                var cm = ChatMessage(role: m.role == "user" ? .user : .assistant,
                                     text: m.text)
                cm.reasoning = m.think.isEmpty ? nil : m.think
                return cm
            }
            if let d = parseDate(s.updated) {
                c.createdAt = d
                c.updatedAt = d
            }
            // 新的排前面，避免 id 撞车
            c.id = UUID()
            st.conversations.append(c)
            added += 1
            total += c.messages.count
        }

        st.conversations.sort { $0.updatedAt > $1.updatedAt }
        st.saveConversations()
        return (added, total)
    }

    private static func parseDate(_ s: String?) -> Date? {
        guard let s, !s.isEmpty else { return nil }
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: s) { return d }
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: s)
    }

    private static func jsString(_ s: String) -> String {
        let d = (try? JSONSerialization.data(withJSONObject: [s])) ?? Data()
        let a = String(data: d, encoding: .utf8) ?? "[\"\"]"
        return String(a.dropFirst().dropLast())
    }
}
