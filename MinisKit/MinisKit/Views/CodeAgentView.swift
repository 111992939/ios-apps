import SwiftUI

/// 编程终端（opencode 风格）：$ 提示符输入任务，AI 执行步骤以终端日志形式流出
@MainActor
struct CodeAgentView: View {
    @EnvironmentObject private var st: AppState
    @StateObject private var engine = ChatEngine()
    @State private var input = ""
    @State private var log: [LogLine] = []
    @FocusState private var focused: Bool
    @AppStorage("pref.codeFont") private var codeFont: Double = 12

    struct LogLine: Identifiable {
        let id = UUID()
        let kind: Kind
        let text: String
        enum Kind { case cmd, out, tool, ok, err }
    }

    private let bg = Color(red: 0.055, green: 0.063, blue: 0.086)

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        if log.isEmpty {
                            Text("""
                            opencode-style 工作台
                            ─────────────────────
                            输入任务，AI 会调用工具改文件、跑命令。
                            例：把 work/index.html 改成暗色主题
                            """)
                            .font(.system(size: codeFont, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .padding(.top, 20)
                        }
                        ForEach(log) { l in
                            line(l).id(l.id)
                        }
                        if st.busy {
                            HStack(spacing: 6) {
                                ProgressView().scaleEffect(0.5)
                                Text(st.statusText.isEmpty ? "运行中…" : st.statusText)
                                    .font(.system(size: codeFont, design: .monospaced))
                                    .foregroundStyle(.secondary)
                            }
                            .id("busy")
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
                .onChange(of: st.busy) { _, _ in
                    withAnimation { proxy.scrollTo("end", anchor: .bottom) }
                }
            }

            HStack(spacing: 6) {
                Text("$")
                    .font(.system(size: codeFont, design: .monospaced))
                    .foregroundStyle(Color(red: 0.45, green: 0.85, blue: 0.5))
                TextField("", text: $input)
                    .font(.system(size: codeFont, design: .monospaced))
                    .foregroundStyle(.white)
                    .tint(.green)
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
                        .foregroundStyle(st.busy ? .red : .green.opacity(0.9))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
            .background(Color(red: 0.09, green: 0.10, blue: 0.13))
        }
        .navigationTitle("编程终端")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("清空") {
                    log.removeAll()
                    st.clearMessages()
                }
                .font(.footnote)
            }
        }
    }

    @ViewBuilder
    private func line(_ l: LogLine) -> some View {
        switch l.kind {
        case .cmd:
            Text("$ " + l.text)
                .font(.system(size: codeFont, design: .monospaced))
                .foregroundStyle(Color(red: 0.45, green: 0.85, blue: 0.5))
        case .out:
            Text(l.text)
                .font(.system(size: codeFont, design: .monospaced))
                .foregroundStyle(.white.opacity(0.92))
                .textSelection(.enabled)
        case .tool:
            Text("⚙ " + l.text)
                .font(.system(size: codeFont, design: .monospaced))
                .foregroundStyle(Color(red: 0.65, green: 0.65, blue: 0.85))
        case .ok:
            Text("✓ " + l.text)
                .font(.system(size: codeFont, design: .monospaced))
                .foregroundStyle(.green)
        case .err:
            Text("✗ " + l.text)
                .font(.system(size: codeFont, design: .monospaced))
                .foregroundStyle(Color(red: 1.0, green: 0.48, blue: 0.45))
        }
    }

    private func send() {
        if st.busy { engine.stop(st); return }
        let t = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        input = ""
        focused = false
        log.append(LogLine(kind: .cmd, text: t))

        let before = st.messages.count
        engine.draft = t
        engine.send(st)
        watch(before)
    }

    /// 跟随对话变化，把工具调用与结果转成终端行
    private func watch(_ before: Int) {
        Task {
            var seen = before
            for _ in 0..<600 {
                try? await Task.sleep(nanoseconds: 200_000_000)
                if st.messages.count > seen {
                    let start = min(seen, st.messages.count)
                    for m in st.messages[start...] {
                        if m.role == .assistant, m.text.isEmpty == false, !m.toolCalls.isEmpty {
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
