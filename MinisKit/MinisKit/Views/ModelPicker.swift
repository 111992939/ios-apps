import SwiftUI

/// 对话页随时切换 / 编辑 / 删除模型
@MainActor
struct ModelPickerSheet: View {
    @EnvironmentObject var st: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var editing: Provider?
    @State private var confirmDelete: Provider?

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
                    Text("左滑可以编辑或删除；点一下切换当前模型。")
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
                        Label("添加模型", systemImage: "plus.circle")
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
                ProviderEditor(provider: p)
                    .environmentObject(st)
            }
            .alert("删除这个模型配置？",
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

    private func row(_ p: Provider) -> some View {
        Button {
            st.currentProviderID = p.id
            st.save()
            dismiss()
        } label: {
            HStack(spacing: 11) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(color(p.kind).opacity(0.15))
                        .frame(width: 34, height: 34)
                    Image(systemName: icon(p.kind))
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(color(p.kind))
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(p.name)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.primary)
                    Text(p.model)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer()

                if p.id == st.current?.id {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.tint)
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

    private func color(_ k: ProviderKind) -> Color {
        switch k {
        case .openAI:    return .blue
        case .anthropic: return .orange
        case .gemini:    return .green
        }
    }

    private func icon(_ k: ProviderKind) -> String {
        switch k {
        case .openAI:    return "cpu"
        case .anthropic: return "a.circle"
        case .gemini:    return "g.circle"
        }
    }
}
