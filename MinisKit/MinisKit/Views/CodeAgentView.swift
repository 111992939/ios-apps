import SwiftUI

/// 编程工作台：任务 → 执行步骤（工具调用）→ 结果
@MainActor
struct CodeAgentView: View {
    @EnvironmentObject private var st: AppState
    @StateObject private var engine = ChatEngine()
    @State private var task = ""
    @FocusState private var focused: Bool

    private var steps: [Step] {
        var out: [Step] = []
        for m in st.messages {
            if m.role == .assistant, !m.toolCalls.isEmpty {
                for tc in m.toolCalls {
                    out.append(Step(name: tc.name, args: summarize(tc.arguments),
                                    state: .running))
                }
            }
            if m.role == .tool {
                if let i = out.lastIndex(where: { $0.state == .running }) {
                    out[i].result = m.text
                    out[i].state = m.text.hasPrefix("error") ? .failed : .done
                }
            }
            if m.role == .assistant, m.toolCalls.isEmpty, !m.text.isEmpty {
                out.append(Step(name: "回答", args: String(m.text.prefix(200)),
                                state: .done, result: m.text))
            }
        }
        return out
    }

    private struct Step: Identifiable {
        let id = UUID()
        var name: String
        var args: String
        var state: State = .running
        var result: String = ""
        enum State { case running, done, failed }
    }

    var body: some View {
        VStack(spacing: 0) {
            // 任务栏
            HStack(spacing: 8) {
                Image(systemName: "hammer.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(.tint)
                TextField("描述任务，比如：给 work/index.html 加个暗色切换", text: $task)
                    .font(.system(size: 13))
                    .focused($focused)
                    .autocorrectionDisabled()
                    .onSubmit { run() }
                Button {
                    run()
                } label: {
                    Image(systemName: st.busy ? "stop.circle.fill" : "play.circle.fill")
                        .font(.system(size: 20))
                        .foregroundStyle(st.busy ? .red : .accentColor)
                }
                .buttonStyle(.plain)
            }
            .padding(10)
            .background(Color(.secondarySystemBackground))

            Divider()

            // 步骤
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 8) {
                        if steps.isEmpty {
                            Text("还没有执行步骤。\n输入一个任务，或者直接说「把 work/xxx 改一下」。")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                                .padding(.top, 30)
                        }
                        ForEach(steps) { s in
                            stepRow(s).id(s.id)
                        }
                        Color.clear.frame(height: 1).id("end")
                    }
                    .padding(12)
                }
                .onChange(of: steps.count) { _, _ in
                    withAnimation { proxy.scrollTo("end", anchor: .bottom) }
                }
            }
        }
        .navigationTitle("编程工作台")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private func stepRow(_ s: Step) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                stateIcon(s.state)
                Text(s.name)
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                if !s.args.isEmpty {
                    Text(s.args)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            if !s.result.isEmpty {
                Text(s.result)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(s.name == "回答" ? 0 : 4)
                    .padding(.leading, 20)
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemBackground),
                    in: RoundedRectangle(cornerRadius: 8))
    }

    @ViewBuilder
    private func stateIcon(_ s: Step.State) -> some View {
        switch s {
        case .running: ProgressView().scaleEffect(0.5).frame(width: 14, height: 14)
        case .done:    Image(systemName: "checkmark.circle.fill").font(.system(size: 12)).foregroundStyle(.green)
        case .failed:  Image(systemName: "xmark.circle.fill").font(.system(size: 12)).foregroundStyle(.red)
        }
    }

    private func summarize(_ json: String) -> String {
        guard let d = json.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any]
        else { return "" }
        // 取第一个字符串参数当摘要
        if let path = obj["path"] as? String { return path }
        if let cmd = obj["command"] as? String { return String(cmd.prefix(60)) }
        if let q = obj["url"] as? String { return String(q.prefix(50)) }
        if let q = obj["text"] as? String { return String(q.prefix(40)) }
        return ""
    }

    private func run() {
        if st.busy {
            engine.stop(st)
            return
        }
        let t = task.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        task = ""
        focused = false
        engine.draft = t
        engine.send(st)
    }
}
