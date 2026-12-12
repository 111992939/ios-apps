import SwiftUI
import UniformTypeIdentifiers

@MainActor
struct BackupView: View {
    @EnvironmentObject var st: AppState

    @State private var msg = ""
    @State private var backups: [URL] = []
    @State private var confirmWipe = false

    var body: some View {
        List {
            Section {
                Button {
                    if let u = ChatArchiveStore.export() {
                        backups = ChatArchiveStore.listBackups()
                        msg = "已导出 \(st.conversations.count) 个对话"
                        ShareBus.shared.share(u)
                    } else {
                        msg = "导出失败"
                    }
                } label: {
                    Label("导出全部对话", systemImage: "square.and.arrow.up")
                }

                Button {
                    FilePick.pick([.json, .item]) { u in
                        guard let u else { return }
                        msg = ChatArchiveStore.importFile(u)
                        st.reloadConversations()
                    }
                } label: {
                    Label("从文件导入", systemImage: "square.and.arrow.down")
                }

                if !msg.isEmpty {
                    Text(msg).font(.footnote).foregroundStyle(.secondary)
                }
            } header: {
                Text("备份")
            } footer: {
                Text("导出的是对话内容，不含 API Key。换机后重新填一次密钥即可。")
            }

            Section {
                if backups.isEmpty {
                    Text("还没有备份")
                        .foregroundStyle(.secondary)
                }
                ForEach(backups, id: \.self) { u in
                    Button {
                        msg = ChatArchiveStore.importFile(u)
                        st.reloadConversations()
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(u.lastPathComponent)
                                    .font(.system(.footnote, design: .monospaced))
                                    .foregroundStyle(.primary)
                                Text(ChatArchiveStore.sizeText(u))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "arrow.clockwise.circle")
                                .foregroundStyle(.tint)
                        }
                    }
                }
            } header: {
                Text("本机备份")
            }

            Section {
                Button(role: .destructive) {
                    confirmWipe = true
                } label: {
                    Label("清空全部对话", systemImage: "trash")
                }
            } footer: {
                Text("只删对话，不影响模型配置和插件。删之前建议先导出。")
            }
        }
        .navigationTitle("备份与恢复")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { backups = ChatArchiveStore.listBackups() }
        .alert("清空全部对话？", isPresented: $confirmWipe) {
            Button("取消", role: .cancel) {}
            Button("清空", role: .destructive) {
                st.wipeAllConversations()
                msg = "已清空"
            }
        } message: {
            Text("这个操作不能撤销")
        }
    }
}
