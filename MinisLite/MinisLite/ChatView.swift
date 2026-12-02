import SwiftUI

@MainActor
final class ChatEngine: ObservableObject {
    @Published var draft = ""
    private var running = false

    static let systemPrompt = """
    你是 MinisLite，一个运行在 iPhone 上的轻量 AI 助手。
    你可以通过工具读写沙盒文件、执行内置命令、抓取网页、跑 JavaScript、查询 DeepSeek 余额。
    工作区根目录是 work/，用户可以在「代码」页编辑你写的文件并预览。

    规则：
    1. 生成网页时用 fs_write 写完整 HTML（可内联 CSS/JS），路径放 work/ 下。
    2. 需要数据时用 http_request 或 console_exec curl。
    3. 涉及计算或 JSON 处理可用 js_eval。
    4. 回答简洁，中文优先。
    5. 不要假装执行了未调用工具的操作。
    """

    func send(_ st: AppState) {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !running else { return }
        guard let p = st.current else {
            st.append(.assistant("请先在「设置」里添加一个 Provider"))
            return
        }
        draft = ""
        st.append(.user(text))
        st.busy = true
        running = true

        Task {
            await loop(st, provider: p)
            st.busy = false
            running = false
        }
    }

    private func loop(_ st: AppState, provider p: Provider) async {
        let key = st.apiKey(for: p)
        for round in 0..<8 {
            st.statusText = round == 0 ? "思考中…" : "工具调用 \(round)…"
            do {
                let reply = try await LLMService.shared.chat(
                    provider: p, key: key,
                    system: Self.systemPrompt,
                    messages: st.messages,
                    tools: ToolRunner.specs)

                var am = ChatMessage(role: .assistant, text: reply.text)
                am.toolCalls = reply.toolCalls
                if !reply.text.isEmpty || !reply.toolCalls.isEmpty {
                    st.append(am)
                }

                if reply.toolCalls.isEmpty { break }

                for tc in reply.toolCalls {
                    st.statusText = "执行 \(tc.name)…"
                    let out = await ToolRunner.shared.run(
                        name: tc.name, arguments: tc.arguments)
                    st.append(ChatMessage(role: .tool, text: out,
                                          toolName: tc.name, toolCallID: tc.id))
                }
            } catch {
                st.append(.assistant("⚠️ \(error.localizedDescription)"))
                break
            }
        }
        st.statusText = ""
    }
}

@MainActor
struct ChatView: View {
    @EnvironmentObject var st: AppState
    @StateObject private var engine = ChatEngine()
    @State private var showTools = false

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        ForEach(st.messages) { m in
                            MessageRow(msg: m).id(m.id)
                        }
                        if st.busy {
                            HStack(spacing: 8) {
                                ProgressView()
                                Text(st.statusText.isEmpty ? "处理中…" : st.statusText)
                                    .font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                        Color.clear.frame(height: 1).id("bottom")
                    }
                    .padding()
                }
                .onChange(of: st.messages.count) { _, _ in
                    withAnimation { proxy.scrollTo("bottom", anchor: .bottom) }
                }
            }

            Divider()

            HStack(alignment: .bottom, spacing: 8) {
                Menu {
                    ForEach(st.providers) { p in
                        Button {
                            st.currentProviderID = p.id; st.save()
                        } label: {
                            Label("\(p.name) · \(p.model)",
                                  systemImage: p.id == st.current?.id
                                    ? "checkmark.circle.fill" : "circle")
                        }
                    }
                } label: {
                    Image(systemName: "cpu")
                        .padding(.vertical, 10).padding(.horizontal, 6)
                }

                TextField("问点什么…", text: $engine.draft, axis: .vertical)
                    .lineLimit(1...5)
                    .padding(10)
                    .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 14))

                Button {
                    engine.send(st)
                } label: {
                    Image(systemName: st.busy ? "hourglass" : "arrow.up.circle.fill")
                        .font(.system(size: 30))
                }
                .disabled(st.busy || engine.draft.isEmpty)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
        }
        .navigationTitle(st.current?.name ?? "MinisLite")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button {
                        st.clearChat()
                    } label: { Label("清空对话", systemImage: "trash") }
                    Button {
                        showTools = true
                    } label: { Label("工具清单", systemImage: "wrench.and.screwdriver") }
                } label: { Image(systemName: "ellipsis.circle") }
            }
        }
        .sheet(isPresented: $showTools) {
            NavigationStack {
                List(ToolRunner.specs) { t in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(t.name).font(.system(.body, design: .monospaced))
                        Text(t.description).font(.caption).foregroundStyle(.secondary)
                    }
                }
                .navigationTitle("\(ToolRunner.specs.count) 个工具")
                .navigationBarTitleDisplayMode(.inline)
            }
        }
    }
}

struct MessageRow: View {
    let msg: ChatMessage

    var body: some View {
        switch msg.role {
        case .user:
            HStack {
                Spacer(minLength: 40)
                Text(msg.text)
                    .padding(10)
                    .background(.tint.opacity(0.15), in: RoundedRectangle(cornerRadius: 14))
            }
        case .assistant:
            VStack(alignment: .leading, spacing: 6) {
                if !msg.text.isEmpty {
                    Text(msg.text).textSelection(.enabled)
                }
                ForEach(msg.toolCalls) { tc in
                    HStack(spacing: 4) {
                        Image(systemName: "wrench.fill").font(.caption2)
                        Text(tc.name).font(.system(.caption, design: .monospaced))
                    }
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(.quaternary.opacity(0.6), in: Capsule())
                }
            }
        case .tool:
            DisclosureGroup {
                Text(msg.text)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } label: {
                Label("\(msg.toolName ?? "tool") 结果", systemImage: "terminal")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        case .system:
            Text(msg.text).font(.caption).foregroundStyle(.secondary)
        }
    }
}
