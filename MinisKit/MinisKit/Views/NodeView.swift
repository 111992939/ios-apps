import SwiftUI

/// Node 运行时：跑 Documents/node/main.js
@MainActor
struct NodeView: View {
    @ObservedObject private var node = NodeRunner.shared
    @State private var out = ""

    var body: some View {
        List {
            Section {
                HStack {
                    Text("状态")
                    Spacer()
                    Text(node.running ? "运行中" : "空闲")
                        .foregroundStyle(node.running ? .green : .secondary)
                }
                if let e = node.lastError {
                    Text(e).font(.footnote).foregroundStyle(.orange)
                }
            } header: {
                Text("Node.js")
            } footer: {
                Text("内置 NodeMobile（Node 18）。脚本在 Documents/node/main.js，可在「文件」App 里改。")
            }

            Section {
                Button {
                    node.start()
                } label: {
                    Label(node.running ? "运行中…" : "运行 main.js",
                          systemImage: "play.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(node.running)

                Button {
                    out = node.outputText()
                } label: {
                    Label("查看输出", systemImage: "doc.text")
                }
            }

            Section {
                Text(out.isEmpty ? "（点「查看输出」）" : out)
                    .font(.system(size: 12, design: .monospaced))
                    .textSelection(.enabled)
            } header: {
                Text("输出")
            }
        }
        .navigationTitle("Node 运行时")
        .navigationBarTitleDisplayMode(.inline)
    }
}
