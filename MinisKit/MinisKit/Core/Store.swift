import Foundation
import Combine

/// 全局状态：provider 列表、当前选择、聊天记录、沙盒工作区
@MainActor
final class AppState: ObservableObject {
    static let shared = AppState()

    @Published var providers: [Provider] = []
    @Published var currentProviderID: UUID?
    @Published var messages: [ChatMessage] = []
    @Published var conversations: [Conversation] = []
    @Published var currentID = UUID()
    @Published var codeCurrentID: UUID?
    @Published var busy = false
    @Published var consoleLines: [ConsoleLine] = []
    @Published var statusText = ""
    /// 分享进来的文件/图片（由 ChatView 消费后清空）
    @Published var incomingFileText: String?
    @Published var incomingFileName: String?
    @Published var incomingImage: Data?

    private let providersKey = "providers.v1"
    private let currentKey   = "currentProvider.v1"

    /// 会话列表文件
    private var conversationsURL: URL {
        let d = FileManager.default.urls(for: .documentDirectory,
                                        in: .userDomainMask)[0]
        return d.appendingPathComponent("conversations.json")
    }

    /// 旧版单会话文件（迁移用）
    private var messagesURL: URL {
        let d = FileManager.default.urls(for: .documentDirectory,
                                         in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(
            at: d, withIntermediateDirectories: true)
        return d.appendingPathComponent("messages.json")
    }
    private var saveTask: Task<Void, Never>?

    var current: Provider? {
        providers.first { $0.id == currentProviderID } ?? providers.first
    }

    init() {
        load()
    }

    // MARK: 持久化

    func load() {
        if let d = UserDefaults.standard.data(forKey: providersKey),
           let list = try? JSONDecoder().decode([Provider].self, from: d) {
            providers = list
        } else {
            providers = [Provider()]
        }
        if let s = UserDefaults.standard.string(forKey: currentKey),
           let u = UUID(uuidString: s) {
            currentProviderID = u
        }
        if currentProviderID == nil { currentProviderID = providers.first?.id }
        loadConversations()
    }

    func save() {
        if let d = try? JSONEncoder().encode(providers) {
            UserDefaults.standard.set(d, forKey: providersKey)
        }
        UserDefaults.standard.set(currentProviderID?.uuidString, forKey: currentKey)
    }

    func addProvider(_ p: Provider) {
        providers.append(p)
        save()
    }

    func removeProvider(_ p: Provider) {
        Keychain.delete(p.keyRef)
        providers.removeAll { $0.id == p.id }
        if currentProviderID == p.id { currentProviderID = providers.first?.id }
        save()
    }

    func update(_ p: Provider) {
        if let i = providers.firstIndex(where: { $0.id == p.id }) {
            providers[i] = p
            save()
        }
    }

    func apiKey(for p: Provider) -> String {
        Keychain.get(p.keyRef) ?? ""
    }

    func setAPIKey(_ key: String, for p: Provider) {
        Keychain.set(key, for: p.keyRef)
    }

    // MARK: 聊天

    func append(_ m: ChatMessage) {
        messages.append(m)
        scheduleSave()
    }

    func clearChat() {
        messages.removeAll()
        saveMessages()
        saveCurrentMessages()
        saveConversations()
    }

    // MARK: 会话管理

    func loadConversations() {
        if let d = try? Data(contentsOf: conversationsURL),
           let v = try? JSONDecoder().decode([Conversation].self, from: d),
           !v.isEmpty {
            conversations = v.sorted { $0.updatedAt > $1.updatedAt }
            currentID = conversations[0].id
            messages = conversations[0].messages
            return
        }
        // 迁移旧版单会话
        var migrated: [ChatMessage] = []
        if let d = try? Data(contentsOf: messagesURL),
           let v = try? JSONDecoder().decode([ChatMessage].self, from: d) {
            migrated = v
        }
        var c = Conversation(title: migrated.isEmpty ? "新对话" : "历史对话")
        c.messages = migrated
        conversations = [c]
        currentID = c.id
        messages = migrated
        saveConversations()
    }

    /// 把当前对话里的工具调用痕迹全部清掉，只保留纯对话。
    /// 用于修复被孤儿 tool 消息污染、导致服务端 400 的历史。
    func repairCurrentMessages() -> (tools: Int, calls: Int) {
        let before = messages.count
        var removedTools = 0
        var clearedCalls = 0
        var out: [ChatMessage] = []
        for var m in messages {
            if m.role == .tool {
                removedTools += 1
                continue
            }
            if m.role == .assistant && !m.toolCalls.isEmpty {
                clearedCalls += m.toolCalls.count
                m.toolCalls = []
                if m.text.isEmpty { m.text = "（这次的工具调用已清理）" }
            }
            out.append(m)
        }
        messages = out
        saveMessages()
        if let i = conversations.firstIndex(where: { $0.id == currentID }) {
            conversations[i].messages = out
            saveConversations()
        }
        return (removedTools, clearedCalls)
    }

    /// 从磁盘重新读对话列表（导入备份后用）
    func reloadConversations() {
        guard let d = try? Data(contentsOf: conversationsURL),
              let v = try? JSONDecoder().decode([Conversation].self, from: d),
              !v.isEmpty else { return }
        conversations = v.sorted { $0.updatedAt > $1.updatedAt }
    }

    /// 清空全部对话，只留一个新的空对话
    func wipeAllConversations() {
        var c = Conversation()
        c.title = "新对话"
        conversations = [c]
        currentID = c.id
        messages = []
        saveConversations()
    }

    // MARK: 编程会话（与普通对话分开）

    var chatConversations: [Conversation] { conversations.filter { $0.kind != "code" } }
    var codeConversations: [Conversation] { conversations.filter { $0.kind == "code" } }

    func newCodeConversation() {
        saveCurrentMessages()
        var c = Conversation()
        c.title = "新任务"
        c.kind = "code"
        conversations.insert(c, at: 0)
        codeCurrentID = c.id
        currentID = c.id
        messages = []
        saveConversations()
    }

    /// 进入编程页时调用：切到最后一个编程会话（没有就新建）
    func enterCode() {
        if let id = codeCurrentID, conversations.contains(where: { $0.id == id }) {
            if currentID != id { switchTo(id) }
        } else if let c = conversations.first(where: { $0.kind == "code" }) {
            codeCurrentID = c.id
            if currentID != c.id { switchTo(c.id) }
        } else {
            newCodeConversation()
        }
    }

    /// 回对话页时调用：如果当前是编程会话，切回最近的普通对话
    func leaveCode() {
        guard conversations.first(where: { $0.id == currentID })?.kind == "code" else { return }
        if let c = conversations.first(where: { $0.kind != "code" }) {
            switchTo(c.id)
        } else {
            newConversation()
        }
    }

    func newConversation() {
        saveCurrentMessages()
        var c = Conversation()
        c.title = "新对话"
        conversations.insert(c, at: 0)
        currentID = c.id
        messages = []
        saveConversations()
    }

    /// 复制指定对话为新对话，内容完全一致
    @discardableResult
    func duplicateConversation(_ id: UUID, activate: Bool = false) -> UUID? {
        saveCurrentMessages()
        guard let src = conversations.first(where: { $0.id == id }) else { return nil }
        var c = Conversation()
        let base = src.title.trimmingCharacters(in: .whitespaces).isEmpty
            ? "对话" : src.title
        c.title = base + " · 分支"
        c.messages = src.messages
        conversations.insert(c, at: 0)
        if activate {
            currentID = c.id
            messages = c.messages
        }
        saveConversations()
        return c.id
    }

    /// 复制当前对话并切过去
    @discardableResult
    func branchConversation() -> UUID? {
        duplicateConversation(currentID, activate: true)
    }

    func switchTo(_ id: UUID) {
        guard id != currentID else { return }
        saveCurrentMessages()
        currentID = id
        messages = conversations.first { $0.id == id }?.messages ?? []
    }

    func togglePin(_ id: UUID) {
        guard let i = conversations.firstIndex(where: { $0.id == id }) else { return }
        conversations[i].pinned = !(conversations[i].pinned ?? false)
        saveConversations()
    }

    /// 批量删除
    func deleteConversations(_ ids: [UUID]) {
        guard !ids.isEmpty else { return }
        let set = Set(ids)
        conversations.removeAll { set.contains($0.id) }
        if conversations.isEmpty {
            var c = Conversation()
            c.title = "新对话"
            conversations = [c]
            currentID = c.id
            messages = []
        } else if set.contains(currentID) {
            currentID = conversations[0].id
            messages = conversations[0].messages
        }
        saveConversations()
    }

    func deleteConversation(_ id: UUID) {
        conversations.removeAll { $0.id == id }
        if conversations.isEmpty {
            var c = Conversation()
            c.title = "新对话"
            conversations = [c]
            currentID = c.id
            messages = []
        } else if currentID == id {
            currentID = conversations[0].id
            messages = conversations[0].messages
        }
        saveConversations()
    }

    func renameConversation(_ id: UUID, to name: String) {
        if let i = conversations.firstIndex(where: { $0.id == id }) {
            conversations[i].title = name
            saveConversations()
        }
    }

    /// 把当前 messages 写回会话对象
    func saveCurrentMessages() {
        guard let i = conversations.firstIndex(where: { $0.id == currentID })
        else { return }
        conversations[i].messages = messages
        conversations[i].updatedAt = Date()
        if conversations[i].title == "新对话", !messages.isEmpty {
            conversations[i].title = conversations[i].autoTitle
        }
    }

    func saveConversations() {
        guard let d = try? JSONEncoder().encode(conversations) else { return }
        try? d.write(to: conversationsURL, options: .atomic)
    }

    // MARK: 旧接口（保留兼容）

    func loadMessages() {
        guard let d = try? Data(contentsOf: messagesURL),
              let v = try? JSONDecoder().decode([ChatMessage].self, from: d)
        else { return }
        messages = v
    }

    /// 防抖保存，避免每来一条工具结果就写盘
    func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 600_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                self?.saveMessages()
                self?.saveCurrentMessages()
                self?.saveConversations()
            }
        }
    }

    func saveMessages() {
        guard let d = try? JSONEncoder().encode(messages) else { return }
        try? d.write(to: messagesURL, options: .atomic)
    }
}

// MARK: - 控制台行

struct ConsoleLine: Identifiable, Equatable {
    enum Kind { case input, output, error }
    var id = UUID()
    var kind: Kind
    var text: String
}
