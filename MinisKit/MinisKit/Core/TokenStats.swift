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

// MARK: - 用量页面

@MainActor
struct UsageView: View {
    @ObservedObject private var stats = TokenStats.shared
    @State private var confirmClear = false

    var body: some View {
        Form {
            Section {
                statRow("今日", stats.today)
                statRow("累计", stats.total)
                HStack {
                    Text("缓存命中率")
                    Spacer()
                    Text(String(format: "%.1f%%", stats.cacheRate * 100))
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("Token")
            } footer: {
                Text("缓存命中指服务端复用了之前的 prompt 前缀，通常按更低价格计费。")
            }

            if !stats.byModel().isEmpty {
                Section("按模型") {
                    ForEach(stats.byModel(), id: \.0) { row in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(row.0).font(.system(.caption, design: .monospaced))
                            HStack(spacing: 10) {
                                mini("入", row.1.prompt)
                                mini("出", row.1.completion)
                                if row.1.cached > 0 {
                                    mini("缓存", row.1.cached)
                                }
                            }
                        }
                        .padding(.vertical, 1)
                    }
                }
            }

            if !stats.entries.isEmpty {
                Section("最近记录") {
                    ForEach(stats.entries.prefix(30)) { e in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(e.model.isEmpty ? "未知模型" : e.model)
                                    .font(.caption)
                                Text(e.date.formatted(date: .omitted,
                                                      time: .standard))
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                            }
                            Spacer()
                            Text("\(e.prompt)/\(e.completion)")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                Section {
                    Button(role: .destructive) {
                        confirmClear = true
                    } label: {
                        Label("清空统计", systemImage: "trash")
                    }
                }
            }
        }
        .navigationTitle("用量")
        .navigationBarTitleDisplayMode(.inline)
        .alert("清空用量统计？", isPresented: $confirmClear) {
            Button("清空", role: .destructive) { stats.clear() }
            Button("取消", role: .cancel) {}
        }
    }

    private func statRow(_ label: String, _ u: Usage) -> some View {
        HStack {
            Text(label)
            Spacer()
            Text("入 \(u.prompt) · 出 \(u.completion)")
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(.secondary)
        }
    }

    private func mini(_ k: String, _ v: Int) -> some View {
        HStack(spacing: 3) {
            Text(k).font(.system(size: 9)).foregroundStyle(.tertiary)
            Text("\(v)").font(.system(size: 10, design: .monospaced))
                .foregroundStyle(.secondary)
        }
    }
}
