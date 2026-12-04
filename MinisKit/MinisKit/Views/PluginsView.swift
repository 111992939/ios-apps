import SwiftUI

@MainActor
struct PluginsView: View {
    @ObservedObject private var store = PluginStore.shared
    @State private var showGuide = false
    @State private var detail: Plugin?
    @State private var confirmDelete: Plugin?

    var body: some View {
        List {
            Section {
                if store.plugins.isEmpty {
                    Text("还没有插件").foregroundStyle(.secondary)
                }
                ForEach(store.plugins) { p in
                    row(p)
                }
            } header: {
                Text("已安装 \(store.plugins.count) 个")
            } footer: {
                Text("开关决定是否把该插件的工具交给模型。关闭后模型看不到这些工具。")
            }

            Section {
                Button {
                    pickJSON()
                } label: {
                    Label("从文件导入 .json", systemImage: "square.and.arrow.down")
                }
                Button {
                    showGuide = true
                } label: {
                    Label("插件编写指南", systemImage: "book")
                }
            } footer: {
                Text("只导入你自己写的或可信来源的插件——插件里的脚本可以发起网络请求。")
            }

            if let e = store.lastError {
                Section {
                    Text(e).font(.caption).foregroundStyle(.red)
                } header: {
                    Text("错误")
                }
            }
        }
        .navigationTitle("插件")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showGuide) {
            NavigationStack { PluginGuideView() }
        }
        .sheet(item: $detail) { p in
            NavigationStack { PluginDetailView(plugin: p) }
        }
        .alert("删除这个插件？",
               isPresented: Binding(
                get: { confirmDelete != nil },
                set: { if !$0 { confirmDelete = nil } })) {
            Button("删除", role: .destructive) {
                if let p = confirmDelete { store.delete(p) }
                confirmDelete = nil
            }
            Button("取消", role: .cancel) { confirmDelete = nil }
        } message: {
            Text("会删除插件文件，工具立即从模型可用列表中移除。")
        }
    }

    private func row(_ p: Plugin) -> some View {
        HStack(alignment: .top, spacing: 11) {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(LinearGradient(
                        colors: [Color.purple.opacity(0.85), Color.blue.opacity(0.7)],
                        startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 34, height: 34)
                Image(systemName: "puzzlepiece.extension.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
            }

            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(p.name).font(.subheadline.weight(.medium))
                    Text("v\(p.version)")
                        .font(.system(size: 9))
                        .foregroundStyle(.tertiary)
                }
                if !p.summary.isEmpty {
                    Text(p.summary)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                Text("\(p.tools.count) 个工具 · \(p.tools.map(\.name).joined(separator: ", "))")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            Toggle("", isOn: Binding(
                get: { p.enabled },
                set: { _ in store.toggle(p) }))
                .labelsHidden()
        }
        .padding(.vertical, 3)
        .contentShape(Rectangle())
        .onTapGesture { detail = p }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(role: .destructive) {
                confirmDelete = p
            } label: {
                Label("删除", systemImage: "trash")
            }
        }
    }

    private func pickJSON() {
        FilePick.pick([.json, .text, .data]) { url in
            guard let url = url else { return }
            Task { @MainActor in
                switch store.importFile(url) {
                case .success(let p):
                    store.lastError = nil
                    try? await Task.sleep(nanoseconds: 100_000_000)
                    detail = p
                case .failure(let e):
                    store.lastError = "导入失败：\(e.localizedDescription)"
                }
            }
        }
    }
}

// MARK: - 插件详情

@MainActor
struct PluginDetailView: View {
    let plugin: Plugin
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            Section("信息") {
                row("名称", plugin.name)
                row("版本", plugin.version)
                if !plugin.author.isEmpty { row("作者", plugin.author) }
                if !plugin.summary.isEmpty { row("说明", plugin.summary) }
                row("文件", plugin.fileName)
            }

            Section("工具") {
                ForEach(plugin.tools) { t in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(t.name)
                            .font(.system(.subheadline, design: .monospaced))
                        Text(t.description)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        if !t.params.isEmpty {
                            Text("参数：" + t.params.keys.sorted().joined(separator: ", "))
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(.tertiary)
                        }
                        DisclosureGroup("查看脚本") {
                            Text(t.script)
                                .font(.system(size: 10.5, design: .monospaced))
                                .textSelection(.enabled)
                                .padding(.top, 4)
                        }
                        .font(.caption2)
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .navigationTitle(plugin.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("完成") { dismiss() }
            }
        }
    }

    private func row(_ k: String, _ v: String) -> some View {
        HStack(alignment: .top) {
            Text(k).foregroundStyle(.secondary)
            Spacer()
            Text(v).multilineTextAlignment(.trailing)
        }
        .font(.subheadline)
    }
}
