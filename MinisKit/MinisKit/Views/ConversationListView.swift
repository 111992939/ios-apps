import SwiftUI

@MainActor
struct ConversationListView: View {
    @EnvironmentObject var st: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var renaming: Conversation?
    @State private var newName = ""
    @State private var confirmDelete: Conversation?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button {
                        st.newConversation()
                        dismiss()
                    } label: {
                        Label("新建对话", systemImage: "square.and.pencil")
                            .fontWeight(.medium)
                    }
                }

                Section {
                    ForEach(st.conversations) { c in
                        row(c)
                    }
                } header: {
                    Text("\(st.conversations.count) 个对话")
                }
            }
            .navigationTitle("对话")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
            .alert("重命名", isPresented: Binding(
                get: { renaming != nil },
                set: { if !$0 { renaming = nil } }
            )) {
                TextField("名称", text: $newName)
                Button("取消", role: .cancel) { renaming = nil }
                Button("保存") {
                    if let r = renaming, !newName.isEmpty {
                        st.renameConversation(r.id, to: newName)
                    }
                    renaming = nil
                }
            }
            .alert("删除这个对话？", isPresented: Binding(
                get: { confirmDelete != nil },
                set: { if !$0 { confirmDelete = nil } }
            )) {
                Button("取消", role: .cancel) { confirmDelete = nil }
                Button("删除", role: .destructive) {
                    if let c = confirmDelete { st.deleteConversation(c.id) }
                    confirmDelete = nil
                }
            } message: {
                Text("消息会永久删除，无法恢复。")
            }
        }
    }

    private func row(_ c: Conversation) -> some View {
        Button {
            st.switchTo(c.id)
            dismiss()
        } label: {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 5) {
                        if c.id == st.currentID {
                            Circle()
                                .fill(Color.accentColor)
                                .frame(width: 6, height: 6)
                        }
                        Text(c.title)
                            .font(.system(size: 14, weight: c.id == st.currentID ? .semibold : .regular))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                    }
                    Text(c.preview)
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                    Text(relative(c.updatedAt))
                        .font(.system(size: 10))
                        .foregroundStyle(.quaternary)
                }
                Spacer()
                Text("\(c.messages.count)")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.tertiary)
            }
            .padding(.vertical, 3)
        }
        .contextMenu {
            Button {
                st.duplicateConversation(c.id)
            } label: {
                Label("复制为新对话", systemImage: "arrow.triangle.branch")
            }
            Button {
                newName = c.title
                renaming = c
            } label: {
                Label("重命名", systemImage: "pencil")
            }
            Button(role: .destructive) {
                confirmDelete = c
            } label: {
                Label("删除", systemImage: "trash")
            }
        }
        .swipeActions {
            Button(role: .destructive) {
                confirmDelete = c
            } label: {
                Label("删除", systemImage: "trash")
            }
        }
    }

    private func relative(_ d: Date) -> String {
        let f = RelativeDateTimeFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.unitsStyle = .short
        return f.localizedString(for: d, relativeTo: Date())
    }
}
