import SwiftUI
import UIKit

@MainActor
final class ChatEngine: ObservableObject {
    @Published var draft = ""
    private var running = false

    static let systemPrompt = """
    你是 MinisKit，一个运行在 iPhone 上的 AI 助手。
    你可以读写沙盒文件、执行内置命令、跑 Python/JS、抓网页、查 DeepSeek 余额、管理子 agent。
    工作区根目录 work/，用户可在「代码」页编辑并预览你写的文件。

    规则：
    1. 生成网页用 fs_write 写完整 HTML，放 work/ 下。
    2. 需要数据用 http_request 或 console_exec curl。
    3. 计算/JSON 处理用 js_eval 或 python_exec。
    4. 回答简洁，中文优先。
    5. 不要假装执行了未调用工具的操作。
    """

    func send(_ st: AppState) {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !running else { return }

        guard let p = st.current else {
            st.append(.assistant("还没有模型。点左上角 ⚙️ → 模型与密钥 添加一个。"))
            return
        }
        if st.apiKey(for: p).isEmpty {
            st.append(.assistant("「\(p.name)」还没有 API Key。点左上角 ⚙️ → 模型与密钥 填入后重试。"))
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
            st.statusText = round == 0 ? "思考中…" : "工具轮次 \(round)…"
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
    @FocusState private var focused: Bool
    @State private var showTools = false

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    if st.messages.isEmpty {
                        emptyState
                    }
                    ForEach(st.messages) { m in
                        MessageRow(msg: m).id(m.id)
                    }
                    if st.busy {
                        HStack(spacing: 8) {
                            ProgressView()
                            Text(st.statusText.isEmpty ? "处理中…" : st.statusText)
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 4)
                    }
                    Color.clear.frame(height: 1).id("bottom")
                }
                .padding(.horizontal, 14)
                .padding(.top, 8)
                .padding(.bottom, 4)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Color(.systemBackground))
            .onTapGesture { focused = false }
            .onChange(of: st.messages.count) { _, _ in
                withAnimation { proxy.scrollTo("bottom", anchor: .bottom) }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { inputBar }
        .navigationTitle(st.current?.name ?? "MinisKit")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                NavigationLink {
                    SettingsHubView()
                } label: {
                    Image(systemName: "gearshape")
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button {
                        st.clearChat()
                    } label: {
                        Label("清空对话", systemImage: "trash")
                    }
                    Button {
                        showTools = true
                    } label: {
                        Label("工具清单", systemImage: "wrench.and.screwdriver")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("完成") { focused = false }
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

    // MARK: 空状态

    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "sparkles")
                .font(.system(size: 42))
                .foregroundStyle(.tint)
            Text("MinisKit")
                .font(.title2.weight(.semibold))
            Text("能写网页、跑 Python、管子 agent、装 IPA")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            if st.providers.isEmpty || st.apiKey(for: st.current ?? Provider()).isEmpty {
                Button {
                    UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!)
                } label: {
                    Label("先去配置模型", systemImage: "gearshape")
                        .font(.footnote)
                }
                .buttonStyle(.bordered)
                .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 60)
    }

    // MARK: 输入栏

    private var inputBar: some View {
        HStack(alignment: .bottom, spacing: 8) {
            Menu {
                ForEach(st.providers) { p in
                    Button {
                        st.currentProviderID = p.id
                        st.save()
                    } label: {
                        Label("\(p.name) · \(p.model)",
                              systemImage: p.id == st.current?.id
                                ? "checkmark.circle.fill" : "circle")
                    }
                }
            } label: {
                Image(systemName: "cpu")
                    .font(.system(size: 17))
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 11)
                    .padding(.horizontal, 4)
            }

            TextField("问点什么…", text: $engine.draft, axis: .vertical)
                .lineLimit(1...5)
                .focused($focused)
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(Color(.secondarySystemBackground),
                            in: RoundedRectangle(cornerRadius: 18, style: .continuous))

            Button {
                focused = false
                engine.send(st)
            } label: {
                Image(systemName: st.busy ? "hourglass" : "arrow.up.circle.fill")
                    .font(.system(size: 31))
                    .foregroundStyle(canSend ? Color.accentColor : Color(.tertiaryLabel))
            }
            .disabled(!canSend)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.bar)
        .overlay(alignment: .top) {
            Divider()
        }
    }

    private var canSend: Bool {
        !st.busy && !engine.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

// MARK: - 气泡

struct MessageRow: View {
    let msg: ChatMessage

    var body: some View {
        switch msg.role {
        case .user:
            HStack {
                Spacer(minLength: 50)
                Text(msg.text)
                    .padding(.horizontal, 13)
                    .padding(.vertical, 9)
                    .background(Color.accentColor.opacity(0.16),
                                in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .textSelection(.enabled)
            }

        case .assistant:
            VStack(alignment: .leading, spacing: 6) {
                if !msg.text.isEmpty {
                    Text(msg.text)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ForEach(msg.toolCalls) { tc in
                    HStack(spacing: 5) {
                        Image(systemName: "wrench.fill").font(.system(size: 9))
                        Text(tc.name).font(.system(size: 11, design: .monospaced))
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(Color(.secondarySystemBackground), in: Capsule())
                    .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

        case .tool:
            DisclosureGroup {
                Text(msg.text)
                    .font(.system(.caption2, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 4)
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "terminal").font(.system(size: 10))
                    Text("\(msg.toolName ?? "tool") 结果")
                        .font(.system(size: 11))
                }
                .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color(.secondarySystemBackground),
                        in: RoundedRectangle(cornerRadius: 9, style: .continuous))

        case .system:
            Text(msg.text).font(.caption2).foregroundStyle(.tertiary)
        }
    }
}
