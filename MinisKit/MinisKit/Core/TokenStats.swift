import SwiftUI

struct UsageEntry: Identifiable, Codable {
    var id = UUID()
    var date = Date()
    var provider = ""
    var model = ""
    var prompt = 0
    var completion = 0
    var cached = 0

    var usage: Usage {
        Usage(prompt: prompt, completion: completion, cached: cached)
    }
}

@MainActor
final class TokenStats: ObservableObject {
    static let shared = TokenStats()
    private let key = "usage.entries.v1"

    @Published var entries: [UsageEntry] = []

    init() { load() }

    // MARK: 汇总

    var total: Usage {
        entries.reduce(Usage()) { $0 + $1.usage }
    }

    var today: Usage {
        let cal = Calendar.current
        return entries.filter { cal.isDateInToday($0.date) }
            .reduce(Usage()) { $0 + $1.usage }
    }

    /// 缓存命中率
    var cacheRate: Double {
        let t = total
        guard t.prompt > 0 else { return 0 }
        return Double(t.cached) / Double(t.prompt)
    }

    func byModel() -> [(String, Usage)] {
        var map: [String: Usage] = [:]
        for e in entries {
            let k = e.model.isEmpty ? "未知" : e.model
            map[k] = (map[k] ?? Usage()) + e.usage
        }
        return map.sorted { $0.value.total > $1.value.total }
            .map { ($0.key, $0.value) }
    }

    // MARK: 记录

    func record(_ e: UsageEntry) {
        guard e.prompt > 0 || e.completion > 0 else { return }
        entries.insert(e, at: 0)
        if entries.count > 500 { entries.removeLast(200) }
        save()
    }

    func clear() {
        entries.removeAll()
        save()
    }

    // MARK: 持久化

    private func load() {
        guard let d = UserDefaults.standard.data(forKey: key),
              let v = try? JSONDecoder().decode([UsageEntry].self, from: d)
        else { return }
        entries = v
    }

    private func save() {
        if let d = try? JSONEncoder().encode(entries) {
            UserDefaults.standard.set(d, forKey: key)
        }
    }
}
