import SwiftUI

@MainActor
struct StorageView: View {
    @EnvironmentObject var ai: AppState
    @EnvironmentObject var sideload: SideloadStore
    @ObservedObject private var plugins = PluginStore.shared
    @ObservedObject private var stats = TokenStats.shared

    @State private var sizes: [String: Int] = [:]
    @State private var confirmAll = false
    @State private var toast: String?

    private var docs: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    private var items: [(id: String, name: String, path: URL?, detail: String)] {
        [
            ("work", "工作区文件", docs.appendingPathComponent("work"),
             "AI 生成的文件、脚本"),
            ("ipa", "导入的 IPA", docs.appendingPathComponent("ipa"),
             "侧载列表里的安装包"),
            ("signed", "签名产物", docs.appendingPathComponent("signed"),
             "签名后的临时包"),
            ("plugins", "插件", docs.appendingPathComponent("plugins"),
             "\(plugins.plugins.count) 个"),
            ("memory", "记忆", docs.appendingPathComponent("memory"),
             "GLOBAL.md 与日志"),
            ("icons", "缓存图标", docs.appendingPathComponent("icons"),
             "App 图标缓存")
        ]
    }

    var body: some View {
        Form {
            Section {
                Button(role: .destructive) {
                    resetWorkspace()
                } label: {
                    Label("重置工作区", systemImage: "arrow.counterclockwise.circle")
                }
            } footer: {
                Text("删掉 work/ 里的全部文件并重建目录。工作区出现读不出的坏文件（os error 31）时用它。")
            }

            Section {
                ForEach(items, id: \.id) { item in
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.name)
                            Text(item.detail)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(sizeText(sizes[item.id] ?? 0))
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(.secondary)
                        Button("清理") {
                            clear(item.id, item.name)
                        }
                        .font(.footnote)
                        .buttonStyle(.bordered)
                        .disabled((sizes[item.id] ?? 0) == 0)
                    }
                    .padding(.vertical, 2)
                }
            } header: {
                HStack {
                    Text("占用")
                    Spacer()
                    Text("共 \(sizeText(sizes.values.reduce(0, +)))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } footer: {
                if let t = toast {
                    Text(t).foregroundStyle(.green)
                }
            }

            Section {
                Button(role: .destructive) {
                    confirmAll = true
                } label: {
                    Label("一键清理全部", systemImage: "trash.circle")
                }
            } footer: {
                Text("会删除工作区、导入的 IPA、插件、记忆和缓存。对话记录和模型配置保留。不可恢复。")
            }
        }
        .navigationTitle("存储与清理")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: measure)
        .alert("确定全部清理？", isPresented: $confirmAll) {
            Button("全部清理", role: .destructive) { clearAll() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("工作区文件、IPA、插件、记忆都会被删除。")
        }
    }

    // MARK: 统计

    private func measure() {
        var out: [String: Int] = [:]
        for item in items {
            guard let url = item.path else { continue }
            out[item.id] = folderSize(url)
        }
        sizes = out
    }

    private func folderSize(_ url: URL) -> Int {
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) else { return 0 }
        var total = 0
        if let en = fm.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey]) {
            for case let f as URL in en {
                total += (try? f.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
            }
        }
        return total
    }

    private func sizeText(_ bytes: Int) -> String {
        if bytes == 0 { return "—" }
        if bytes < 1024 { return "\(bytes) B" }
        if bytes < 1024 * 1024 { return String(format: "%.0f KB", Double(bytes) / 1024) }
        return String(format: "%.1f MB", Double(bytes) / 1024 / 1024)
    }

    private func resetWorkspace() {
        let fm = FileManager.default
        let work = docs.appendingPathComponent("work")
        try? fm.removeItem(at: work)
        try? fm.createDirectory(at: work, withIntermediateDirectories: true)
        measure()
        toast = "工作区已重置"
    }

    // MARK: 清理

    private func clear(_ id: String, _ name: String) {
        guard let item = items.first(where: { $0.id == id }),
              let url = item.path else { return }
        wipe(url)
        afterClear(id)
        measure()
        toast = "已清理 \(name)"
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { toast = nil }
    }

    private func clearAll() {
        for item in items {
            if let url = item.path { wipe(url) }
            afterClear(item.id)
        }
        measure()
        toast = "已全部清理"
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { toast = nil }
    }

    private func wipe(_ url: URL) {
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(at: url,
                                                      includingPropertiesForKeys: nil)
        else { return }
        for i in items { try? fm.removeItem(at: i) }
    }

    /// 清理后同步内存状态
    private func afterClear(_ id: String) {
        switch id {
        case "ipa":
            sideload.apps.removeAll { $0.ipaPath.hasPrefix("ipa/") }
            sideload.save()
        case "plugins":
            plugins.load()
        case "memory":
            MemoryStore.shared.reload()
        default:
            break
        }
    }
}
