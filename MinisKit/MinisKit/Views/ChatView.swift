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
    1. 生成网页用 fs_write 写完整 HTML，放 work/ 下；写完后用 open_url 打开给用户预览。
    2. 需要资料用 web_read 读正文，用 http_request 调接口。
    3. 计算、批量文本处理、JSON 用 python_exec 或 js_eval。
    4. 要在设备上执行命令用 console_exec（支持 ls/cat/grep/sed/curl 等 34 条）。
    5. 操作网页：browser_navigate 打开 → browser_text 读内容 →
       browser_click 点链接/按钮 → browser_type 填表单 → browser_scroll 翻页。
       用户能在「浏览器」面板实时看到你的每一步，所以边做边说明你在干什么。
    6. 遇到可以并行完成的独立子任务（比如同时查三个网站、批量生成多个文件），
       直接调用 spawn_subagent 派发，不要问用户要不要派；之后用 subagent_wait 收结果。
    7. 回答简洁，中文优先。
    8. 不要假装执行了未调用工具的操作。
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
        let maxRounds = UserDefaults.standard.object(forKey: "pref.maxRounds") as? Int ?? 8
        for round in 0..<max(1, maxRounds) {
            st.statusText = round == 0 ? "思考中…" : "工具轮次 \(round)…"
            do {
                let reply = try await LLMService.shared.chat(
                    provider: p, key: key,
                    system: Self.systemPrompt,
                    messages: st.messages,
                    tools: ToolRunner.specs)

                if !reply.usage.isEmpty {
                    TokenStats.shared.record(UsageEntry(
                        provider: p.name, model: p.model,
                        prompt: reply.usage.prompt,
                        completion: reply.usage.completion,
                        cached: reply.usage.cached))
                }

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
    @ObservedObject private var browser = BrowserBus.shared
    @State private var showModels = false

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    if st.messages.isEmpty {
                        emptyState
                    }
                    ForEach(st.messages) { m in
                        MessageRow(msg: m)
                            .id(m.id)
                            .contextMenu {
                                if !m.text.isEmpty {
                                    Button {
                                        UIPasteboard.general.string = m.text
                                    } label: {
                                        Label("复制这条", systemImage: "doc.on.doc")
                                    }
                                }
                            }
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
                .textSelection(.enabled)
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
        .onChange(of: browser.handoff) { _, v in
            guard let v = v else { return }
            engine.draft = v
            browser.handoff = nil
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Button {
                    showModels = true
                } label: {
                    HStack(spacing: 3) {
                        Text(hasKey ? (st.current?.name ?? "MinisKit") : "MinisKit")
                            .font(.headline)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 9, weight: .semibold))
                    }
                    .foregroundStyle(.primary)
                }
            }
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
                    if !st.messages.isEmpty {
                        Text("已保存 \(st.messages.count) 条")
                            .font(.caption2)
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
        .sheet(isPresented: $showModels) {
            ModelPickerSheet().environmentObject(st)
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
        VStack(spacing: 18) {
            ZStack {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [Color.accentColor.opacity(0.22),
                                     Color.accentColor.opacity(0.04)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing)
                    )
                    .frame(width: 96, height: 96)

                Image(systemName: "sparkles")
                    .font(.system(size: 38, weight: .medium))
                    .foregroundStyle(
                        LinearGradient(
                            colors: [Color.accentColor, Color.accentColor.opacity(0.65)],
                            startPoint: .top,
                            endPoint: .bottom)
                    )
            }

            VStack(spacing: 6) {
                Text("MinisKit")
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                Text("写网页 · 跑 Python · 管子 agent · 装 IPA")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            if !hasKey {
                NavigationLink {
                    SettingsHubView()
                } label: {
                    Label("先去配置模型", systemImage: "gearshape.fill")
                        .font(.footnote.weight(.medium))
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
            } else {
                HStack(spacing: 8) {
                    chip("globe", "查资料")
                    chip("chevron.left.forwardslash.chevron.right", "写代码")
                    chip("terminal", "跑命令")
                }
                .padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 52)
    }

    private func chip(_ icon: String, _ label: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon).font(.system(size: 10))
            Text(label).font(.system(size: 11))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color(.secondarySystemBackground), in: Capsule())
        .foregroundStyle(.secondary)
    }

    // MARK: 输入栏

    private var inputBar: some View {
        HStack(alignment: .bottom, spacing: 8) {
            Button {
                showModels = true
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: "cube.fill")
                        .font(.system(size: 8, weight: .semibold))
                    Text(shortModel)
                        .font(.system(size: 10, weight: .medium))
                        .lineLimit(1)
                }
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(Color(.secondarySystemBackground), in: Capsule())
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
        .background(.ultraThinMaterial)
        .overlay(alignment: .top) {
            Divider()
        }
    }

    /// 模型短名，用于输入栏胶囊
    private var shortModel: String {
        let m = st.current?.model ?? "模型"
        let tail = m.split(separator: "/").last.map(String.init) ?? m
        return tail.count > 11 ? String(tail.prefix(11)) : tail
    }

    private var hasKey: Bool {
        guard let p = st.current else { return false }
        return !st.apiKey(for: p).isEmpty
    }

    private var canSend: Bool {
        !st.busy && !engine.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

// MARK: - 气泡

struct MessageRow: View {
    @AppStorage("pref.chatFont") private var font: Double = 16
    let msg: ChatMessage

    var body: some View {
        switch msg.role {
        case .user:
            HStack {
                Spacer(minLength: 50)
                Text(msg.text)
                    .font(.system(size: font))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(
                        LinearGradient(
                            colors: [Color.accentColor,
                                     Color.accentColor.opacity(0.82)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing),
                        in: RoundedRectangle(cornerRadius: 17, style: .continuous))
                    .textSelection(.enabled)
            }

        case .assistant:
            HStack(alignment: .top, spacing: 9) {
                RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                    .fill(Color.accentColor.opacity(0.45))
                    .frame(width: 3)
                    .padding(.vertical, 2)

                VStack(alignment: .leading, spacing: 6) {
                if !msg.text.isEmpty {
                    Text(msg.text)
                        .font(.system(size: font))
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
