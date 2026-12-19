import SwiftUI

/// 创造模式页：对话界面由 Documents/creative 里的 HTML/CSS/JS 决定
@MainActor
struct CreativePage: View {
    @ObservedObject private var session = CreativeSession.shared
    @State private var showEditor = false
    @State private var source = ""

    var body: some View {
        VStack(spacing: 0) {
            CreativeChatView()
        }
        .navigationTitle("创造模式")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                HStack(spacing: 14) {
                    Button {
                        loadSource()
                        showEditor = true
                    } label: {
                        Image(systemName: "pencil")
                            .font(.system(size: 14))
                    }
                    Button {
                        session.reload()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                }
            }
        }
        .sheet(isPresented: $showEditor) {
            editorSheet
        }
        .onAppear {
            session.installTemplateIfNeeded()
        }
    }

    private var editorSheet: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack(spacing: 6) {
                    Image(systemName: "doc.text")
                    Text("creative/index.html")
                        .font(.system(size: 11, design: .monospaced))
                    Spacer()
                    Text("\(source.count) 字")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Color(.secondarySystemBackground))

                TextEditor(text: $source)
                    .font(.system(size: 12, design: .monospaced))
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .padding(.horizontal, 6)
            }
            .navigationTitle("编辑界面源码")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { showEditor = false }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("保存") {
                        saveSource()
                        showEditor = false
                    }
                    .fontWeight(.semibold)
                }
            }
        }
    }

    private var indexFile: URL {
        CreativeSession.shared.dir.appendingPathComponent("index.html")
    }

    private func loadSource() {
        source = (try? String(contentsOf: indexFile, encoding: .utf8)) ?? ""
    }

    private func saveSource() {
        try? source.write(to: indexFile, atomically: true, encoding: .utf8)
        // 清掉签名，让它下一次检查时认为变过
        session.checkFiles()
        session.reload()
    }
}
