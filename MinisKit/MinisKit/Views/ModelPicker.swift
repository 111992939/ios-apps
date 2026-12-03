import SwiftUI

/// 对话页随时切换 / 编辑 / 删除模型；支持一个配置下切换多个模型
@MainActor
struct ModelPickerSheet: View {
    @EnvironmentObject var st: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var editing: Provider?
    @State private var confirmDelete: Provider?
    @State private var pickModelFor: Provider?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(st.providers) { p in
                        row(p)
                    }
                } header: {
                    Text("已配置 \(st.providers.count) 个")
                } footer: {
                    Text("左滑可编辑或删除；点多模型配置可切换具体模型。")
                }

                Section {
                    Menu {
                        ForEach(Provider.presets) { preset in
                            Button {
                                var p = preset
                                p.id = UUID()
                                p.keyRef = UUID().uuidString
                                st.addProvider(p)
                                editing = p
                            } label: {
                                Text("\(preset.name) · \(preset.model)")
                            }
                        }
                    } label: {
                        Label("添加配置", systemImage: "plus.circle")
                    }
                }
            }
            .navigationTitle("模型")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
            .sheet(item: $editing) { p in
                ProviderEditor(provider: p).environmentObject(st)
            }
            .sheet(item: $pickModelFor) { p in
                ModelListSheet(provider: p) { model in
                    apply(p, model)
                }
                .environmentObject(st)
            }
            .alert("删除这个配置？",
                   isPresented: Binding(
                    get: { confirmDelete != nil },
                    set: { if !$0 { confirmDelete = nil } })) {
                Button("删除", role: .destructive) {
                    if let p = confirmDelete { st.removeProvider(p) }
                    confirmDelete = nil
                }
                Button("取消", role: .cancel) { confirmDelete = nil }
            } message: {
                Text("会同时删除保存的 API Key，无法恢复。")
            }
        }
    }

    // MARK: 行

    private func row(_ p: Provider) -> some View {
        Button {
            if p.models.count > 1 {
                pickModelFor = p
            } else {
                apply(p, p.model)
            }
        } label: {
            HStack(spacing: 11) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(LinearGradient(
                            colors: [tint(p.kind).opacity(0.9),
                                     tint(p.kind).opacity(0.6)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing))
                        .frame(width: 36, height: 36)
                    Image(systemName: icon(p.kind))
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(p.name)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.primary)
                    HStack(spacing: 4) {
                        Text(p.model)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        if p.models.count > 1 {
                            Text("· \(p.models.count)")
                                .font(.system(size: 10))
                                .foregroundStyle(.tertiary)
                        }
                    }
                }

                Spacer()

                if p.id == st.current?.id {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.tint)
                } else if p.models.count > 1 {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.vertical, 2)
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(role: .destructive) {
                confirmDelete = p
            } label: {
                Label("删除", systemImage: "trash")
            }
            Button {
                editing = p
            } label: {
                Label("编辑", systemImage: "pencil")
            }
            .tint(.blue)
        }
    }

    private func apply(_ p: Provider, _ model: String) {
        var np = p
        np.model = model
        st.update(np)
        st.currentProviderID = p.id
        st.save()
        dismiss()
    }

    private func tint(_ k: ProviderKind) -> Color {
        switch k {
        case .openAI:    return .blue
        case .anthropic: return .orange
        case .gemini:    return .green
        }
    }

    private func icon(_ k: ProviderKind) -> String {
        switch k {
        case .openAI:    return "cpu"
        case .anthropic: return "a.circle.fill"
        case .gemini:    return "g.circle.fill"
        }
    }
}

/// 一个配置下的模型列表
@MainActor
struct ModelListSheet: View {
    @EnvironmentObject var st: AppState
    let provider: Provider
    let onPick: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var filter = ""

    var filtered: [String] {
        filter.isEmpty ? provider.models
            : provider.models.filter { $0.localizedCaseInsensitiveContains(filter) }
    }

    var body: some View {
        NavigationStack {
            List(filtered, id: \.self) { m in
                Button {
                    onPick(m)
                    dismiss()
                } label: {
                    HStack {
                        Text(m)
                            .font(.system(size: 13, design: .monospaced))
                            .foregroundStyle(.primary)
                        Spacer()
                        if m == provider.model {
                            Image(systemName: "checkmark").foregroundStyle(.tint)
                        }
                    }
                }
            }
            .searchable(text: $filter, prompt: "搜索模型")
            .navigationTitle("\(provider.name) · \(provider.models.count) 个")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }
                }
            }
        }
    }
}
