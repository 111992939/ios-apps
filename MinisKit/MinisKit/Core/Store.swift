import Foundation
import Combine

/// 全局状态：provider 列表、当前选择、聊天记录、沙盒工作区
@MainActor
final class AppState: ObservableObject {
    static let shared = AppState()

    @Published var providers: [Provider] = []
    @Published var currentProviderID: UUID?
    @Published var messages: [ChatMessage] = []
    @Published var busy = false
    @Published var consoleLines: [ConsoleLine] = []
    @Published var statusText = ""

    private let providersKey = "providers.v1"
    private let currentKey   = "currentProvider.v1"

    /// 对话记录文件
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
            providers = [Provider.presets[0]]
        }
        if let s = UserDefaults.standard.string(forKey: currentKey),
           let u = UUID(uuidString: s) {
            currentProviderID = u
        }
        if currentProviderID == nil { currentProviderID = providers.first?.id }
        loadMessages()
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
    }

    // MARK: 对话持久化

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
            await MainActor.run { self?.saveMessages() }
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
