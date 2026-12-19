import SwiftUI

/// 编程（opencode 风格）：左侧会话列表 + 中间对话流 + 底部命令输入
@MainActor
struct CodeAgentView: View {
    @EnvironmentObject private var st: AppState
    @StateObject private var engine = ChatEngine()
    @State private var input = ""
    @State private var log: [LogLine] = []
    @State private var showSide = true
    @State private var showModels = false
    @State private var modelQuery = ""
    private let commands: [(cmd: String, desc: String)] = [("/new", "新会话"), ("/clear", "清屏"), ("/model", "当前模型"), ("/help", "帮助")]
    @FocusState private var focused: Bool
    @AppStorage("pref.codeFont") private var codeFont: Double = 12

    struct LogLine: Identifiable {
        let id = UUID()
        let kind: Kind
        let text: String
        enum Kind { case cmd, out, tool, ok, err, info }
    }

    private let banner = " ██╗    ██╗   ██╗███╗   ███╗ ██████╗\n ██║    ██║   ██║████╗ ████║██╔═══██╗\n ██║    ██║   ██║██╔████╔██║██║   ██║\n ██║    ██║   ██║██║╚██╔╝██║██║   ██║\n ███████╗╚██████╔╝██║ ╚═╝ ██║╚██████╔╝\n ╚══════╝ ╚═════╝ ╚═╝     ╚═╝ ╚═════╝"

    private let bg = Color(red: 0.094, green: 0.094, blue: 0.102)
    private let panel = Color(red: 0.125, green: 0.125, blue: 0.137)
    private let fg = Color(red: 0.89, green: 0.89, blue: 0.91)
    private let dim = Color(red: 0.55, green: 0.55, blue: 0.60)
    private let accent = Color(red: 1.0, green: 0.62, blue: 0.20)

    var body: some View {
        HStack(spacing: 0) {
            if showSide {
                sideList
                    .transition(.move(edge: .leading))
            }
            VStack(spacing: 0) {
                topBar
                logView
                inputBar
            }
        }
        .background(bg)
        .onAppear { st.enterCode() }
        .sheet(isPresented: $showModels) {
            modelSheet
        }
    }

    private var modelSheet: some View {
        NavigationStack {
            List {
                ForEach(st.providers) { p in
                    Section(p.name) {
                        let ms: [String] = (p.models.isEmpty ? [p.model] : p.models)
                            .filter { modelQuery.isEmpty
                                || $0.lowercased().contains(modelQuery.lowercased())
                                || p.name.lowercased().contains(modelQuery.lowercased()) }
                        ForEach(ms, id: \.self) { m in
                            Button {
                                var np = p
                                np.model = m
                                st.update(np)
                                st.currentProviderID = p.id
                                log.append(LogLine(kind: .ok,
                                    text: "已切换模型：\(p.name) · \(m)"))
                                showModels = false
                            } label: {
                                HStack {
                                    Text(m)
                                        .font(.system(size: 12, design: .monospaced))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    Spacer()
                                    if p.id == st.current?.id && p.model == m {
                                        Image(systemName: "checkmark").foregroundStyle(.tint)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .searchable(text: $modelQuery, prompt: "搜索模型")
            .navigationTitle("选择模型")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { showModels = false }
                }
            }
        }
    }

    // MARK: 左侧会话

    private var sideList: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "chevron.left.forwardslash.chevron.right")
                    .font(.system(size: 11))
                    .foregroundStyle(accent)
                Text("会话")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(dim)
                Spacer()
                Button {
                    st.newCodeConversation()
                    log.removeAll()
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 12))
                        .foregroundStyle(dim)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)

            ScrollView {
                VStack(alignment: .leading, spacing: 1) {
                    ForEach(st.codeConversations.prefix(50)) { c in
                        Button {
                            st.switchTo(c.id)
                            log.removeAll()
                        } label: {
                            HStack(spacing: 5) {
                                Circle()
                                    .fill(c.id == st.currentID ? accent : dim.opacity(0.4))
                                    .frame(width: 5, height: 5)
                                Text(c.title)
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(c.id == st.currentID ? fg : dim)
                                    .lineLimit(1)
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(c.id == st.currentID
                                        ? Color.white.opacity(0.06)
                                        : Color.clear)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 4)
            }
        }
        .frame(width: 170)
        .background(panel)
    }

    // MARK: 顶部条

    private var topBar: some View {
        HStack(spacing: 8) {
            Button {
                withAnimation(.easeInOut(duration: 0.18)) { showSide.toggle() }
            } label: {
                Image(systemName: "sidebar.left")
                    .font(.system(size: 13))
                    .foregroundStyle(dim)
            }
            .buttonStyle(.plain)

            Button {
                showModels = true
            } label: {
                HStack(spacing: 5) {
                    Text(st.current?.name ?? "模型")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(fg)
                    Text(st.current?.model ?? "")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(dim)
                        .lineLimit(1)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 9))
                        .foregroundStyle(dim)
                }
            }
            .buttonStyle(.plain)

            Spacer()

            if st.busy {
                ProgressView().scaleEffect(0.5)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(panel)
    }

    // MARK: 日志

    /// 直接由 st.messages 渲染（不再靠本地 log + watch）
    private var msgLines: [LogLine] {
        var out: [LogLine] = []
        for m in st.messages {
            switch m.role {
            case .user:
                out.append(LogLine(kind: .cmd, text: m.text))
            case .assistant:
                for tc in m.toolCalls {
                    out.append(LogLine(kind: .tool, text: summarize(tc)))
                }
                if !m.text.isEmpty { out.append(LogLine(kind: .out, text: m.text)) }
            case .tool:
                out.append(LogLine(kind: m.text.hasPrefix("error") ? .err : .ok,
                                   text: String(m.text.prefix(400))))
            case .system:
                break
            }
        }
        return out
    }

    private var logView: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    if log.isEmpty && msgLines.isEmpty {
                        Text(banner)
                            .font(.system(size: 7.5, design: .monospaced))
                            .foregroundStyle(accent)
                        Text("""
                        opencode · 编程终端
                        ─────────────────
                        > 输入任务，回车执行
                        > /new 新会话   /clear 清屏   /help 帮助
                        """)
                        .font(.system(size: codeFont, design: .monospaced))
                        .foregroundStyle(dim)
                        .padding(.top, 24)
                    }
                    ForEach(log) { l in
                        line(l).id(l.id)
                    }
                    ForEach(msgLines) { l in
                        line(l).id(l.id)
                    }
                    Color.clear.frame(height: 1).id("end")
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(bg)
            .onChange(of: log.count) { _, _ in
                withAnimation { proxy.scrollTo("end", anchor: .bottom) }
            }
        }
    }

    @ViewBuilder
    private func line(_ l: LogLine) -> some View {
        switch l.kind {
        case .cmd:
            Text("> " + l.text)
                .font(.system(size: codeFont, design: .monospaced))
                .foregroundStyle(accent)
        case .out:
            Text(l.text)
                .font(.system(size: codeFont, design: .monospaced))
                .foregroundStyle(fg)
                .textSelection(.enabled)
        case .tool:
            Text("  ⚙ " + l.text)
                .font(.system(size: codeFont, design: .monospaced))
                .foregroundStyle(Color(red: 0.65, green: 0.65, blue: 0.85))
        case .ok:
            Text("  ✓ " + l.text)
                .font(.system(size: codeFont, design: .monospaced))
                .foregroundStyle(Color(red: 0.45, green: 0.85, blue: 0.55))
        case .err:
            Text("  ✗ " + l.text)
                .font(.system(size: codeFont, design: .monospaced))
                .foregroundStyle(Color(red: 1.0, green: 0.48, blue: 0.45))
        case .info:
            Text(l.text)
                .font(.system(size: codeFont, design: .monospaced))
                .foregroundStyle(dim)
        }
    }

    // MARK: 输入

    private var inputBar: some View {
        VStack(spacing: 0) {
            if input.hasPrefix("/") && !input.contains(" ") {
                let matches = commands.filter { $0.cmd.hasPrefix(input.lowercased()) }
                if !matches.isEmpty {
                    HStack(spacing: 10) {
                        ForEach(matches, id: \.cmd) { c in
                            Button { input = c.cmd } label: {
                                Text(c.cmd).font(.system(size: 11, design: .monospaced)).foregroundStyle(accent)
                                Text(c.desc).font(.system(size: 11)).foregroundStyle(dim)
                            }.buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 10).padding(.vertical, 5)
                }
            }
        HStack(spacing: 6) {
            Text(">")
                .font(.system(size: codeFont, design: .monospaced))
                .foregroundStyle(accent)
            TextField("", text: $input)
                .font(.system(size: codeFont, design: .monospaced))
                .foregroundStyle(fg)
                .tint(accent)
                .focused($focused)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .onSubmit { send() }
            Button {
                if st.busy { engine.stop(st); return }
                send()
            } label: {
                Image(systemName: st.busy ? "stop.circle.fill" : "arrow.up.circle.fill")
                    .font(.system(size: 18))
                    .foregroundStyle(st.busy ? .red : accent)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
        .background(panel)
        }
    }

    private func send() {
        if st.busy { engine.stop(st); return }
        let t = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        input = ""
        focused = false

        if t.hasPrefix("/") {
            log.append(LogLine(kind: .cmd, text: t))
            // /model <name>
            let parts = t.split(separator: " ").map(String.init)
            if parts.count >= 2 && parts[0].lowercased() == "/model" {
                let want = parts[1].lowercased()
                if let p = st.providers.first(where: {
                    $0.name.lowercased() == want || $0.model.lowercased().contains(want)
                }) {
                    st.currentProviderID = p.id
                    log.append(LogLine(kind: .ok, text: "已切换到 \(p.name) · \(p.model)"))
                } else {
                    log.append(LogLine(kind: .err, text: "没有 \(parts[1])"))
                }
                return
            }
            switch t.lowercased() {
            case "/help":
                log.append(LogLine(kind: .info,
                    text: "/new 新会话  /clear 清屏  /model 模型  /help"))
            case "/new":
                st.newConversation(); log.removeAll()
            case "/clear":
                log.removeAll()
            case "/model":
                let names = st.providers.map { $0.name }
                if names.isEmpty {
                    log.append(LogLine(kind: .info, text: "没有配置模型"))
                } else {
                    log.append(LogLine(kind: .info,
                        text: "模型：" + names.joined(separator: " / ") + "（用 /model <名字> 切换）"))
                }
            default:
                log.append(LogLine(kind: .err, text: "未知命令：\(t)"))
            }
            return
        }

        engine.draft = t
        engine.send(st)
    }

    private func watch(_ before: Int) {
        Task {
            var seen = before
            for _ in 0..<600 {
                try? await Task.sleep(nanoseconds: 200_000_000)
                if st.messages.count > seen {
                    let start = min(seen, st.messages.count)
                    for m in st.messages[start...] {
                        if m.role == .assistant, !m.toolCalls.isEmpty {
                            for tc in m.toolCalls {
                                log.append(LogLine(kind: .tool, text: summarize(tc)))
                            }
                        } else if m.role == .assistant, !m.text.isEmpty {
                            log.append(LogLine(kind: .out, text: m.text))
                        } else if m.role == .tool {
                            log.append(LogLine(kind: m.text.hasPrefix("error") ? .err : .ok,
                                               text: String(m.text.prefix(400))))
                        }
                    }
                    seen = st.messages.count
                }
                if !st.busy && st.messages.count >= seen { break }
            }
        }
    }

    private func summarize(_ tc: ToolCall) -> String {
        guard let d = tc.arguments.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any]
        else { return tc.name }
        if let p = obj["path"] as? String { return "\(tc.name) \(p)" }
        if let c = obj["command"] as? String { return "\(tc.name) \(c.prefix(50))" }
        if let u = obj["url"] as? String { return "\(tc.name) \(u.prefix(40))" }
        return tc.name
    }
}
