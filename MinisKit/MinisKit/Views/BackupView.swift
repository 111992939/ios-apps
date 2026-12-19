import SwiftUI
import UniformTypeIdentifiers

@MainActor
struct BackupView: View {
    @EnvironmentObject var st: AppState

    @State private var msg = ""
    @State private var backups: [URL] = []
    @State private var confirmWipe = false

    private func importDeepSeek(_ u: URL) async {
        msg = "正在解包…"
        let scoped = u.startAccessingSecurityScopedResource()
        defer { if scoped { u.stopAccessingSecurityScopedResource() } }

        guard let data = try? Data(contentsOf: u) else {
            msg = "读不到这个文件"
            return
        }
        let (payload, err) = await DeepSeekImport.parse(zipData: data)
        guard let p = payload else {
            msg = err.isEmpty ? "解析失败" : err
            return
        }
        let r = DeepSeekImport.save(p)
        msg = "已导入 \(r.added) 个对话，共 \(r.msgs) 条消息"
        st.reloadConversations()
    }

    var body: some View {
        List {
            Section {
                Button {
                    if let u = BackupManager.export() {
                        msg = "加密备份已生成（含密钥）"
                        ShareBus.shared.share(u)
                    } else {
                        msg = "导出失败"
                    }
                } label: {
                    Label("加密备份（含密钥）", systemImage: "lock.doc.fill")
                }

                Button {
                    FilePick.pick([.data]) { u in
                        guard let u else { return }
                        msg = BackupManager.restore(from: u)
                        st.reloadConversations()
                    }
                } label: {
                    Label("从加密备份恢复", systemImage: "lock.open.doc")
                }
            } header: {
                Text("完整备份（AES 加密）")
            } footer: {
                Text("包含 API 密钥、模型配置、对话、预设、提示词、日记、习惯。密钥内置在 App 里，别的工具打不开这个 .lumo 文件。")
            }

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
                    FilePick.pick([.zip]) { u in
                        guard let u else { return }
                        Task { await importDeepSeek(u) }
                    }
                } label: {
                    Label("导入 DeepSeek 对话", systemImage: "arrow.down.doc")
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
