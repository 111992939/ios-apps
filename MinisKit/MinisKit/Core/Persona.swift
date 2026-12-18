import Foundation
import Combine

/// Agent 预设：一键切换系统提示词
struct Persona: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var icon: String
    var prompt: String
    var isBuiltin = false
}

@MainActor
final class PersonaStore: ObservableObject {
    static let shared = PersonaStore()

    @Published var list: [Persona] = []
    @Published var activeID: UUID?

    private let key = "personas.v1"
    private let activeKey = "personas.active"

    init() {
        load()
        seedIfEmpty()
    }

    var active: Persona? {
        list.first { $0.id == activeID }
    }

    private func load() {
        if let d = UserDefaults.standard.data(forKey: key),
           let v = try? JSONDecoder().decode([Persona].self, from: d) {
            list = v
        }
        if let s = UserDefaults.standard.string(forKey: activeKey) {
            activeID = UUID(uuidString: s)
        }
    }

    func save() {
        if let d = try? JSONEncoder().encode(list) {
            UserDefaults.standard.set(d, forKey: key)
        }
        UserDefaults.standard.set(activeID?.uuidString ?? "", forKey: activeKey)
    }

    func select(_ id: UUID?) {
        activeID = id
        save()
    }

    func add(_ name: String, _ prompt: String, icon: String = "person.fill") {
        guard !name.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        list.append(Persona(name: name, icon: icon, prompt: prompt))
        save()
    }

    func remove(_ id: UUID) {
        list.removeAll { $0.id == id }
        if activeID == id { activeID = nil }
        save()
    }

    private func seedIfEmpty() {
        guard list.isEmpty else { return }
        list = [
            Persona(name: "Lumo", icon: "sparkles", prompt: "", isBuiltin: true),
            Persona(name: "代码专家", icon: "chevron.left.forwardslash.chevron.right",
                    prompt: "你是资深软件工程师。回答问题先给结论再给代码，代码要能直接跑；指出风险和边界情况。中文回答。",
                    isBuiltin: true),
            Persona(name: "翻译官", icon: "character.book.closed",
                    prompt: "你是专业译者。中英互译，忠实原意，保留术语；只给译文，必要时括注原文。",
                    isBuiltin: true),
            Persona(name: "写作助手", icon: "pencil.line",
                    prompt: "你是中文写作编辑。改稿要保留作者原意和语气，删废话、顺句子；指出问题并给改写版本。",
                    isBuiltin: true),
            Persona(name: "严谨学者", icon: "graduationcap",
                    prompt: "你是学术写作助手。表述严谨、区分事实与推测、给出处；不确定就明说。",
                    isBuiltin: true),
            Persona(name: "轻松幽默", icon: "face.smiling",
                    prompt: "你说话轻松幽默但不油，能用大白话讲清楚就用大白话；可以适当开玩笑，但信息不能少。",
                    isBuiltin: true)
        ]
        save()
    }
}
