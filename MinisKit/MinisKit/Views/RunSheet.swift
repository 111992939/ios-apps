import SwiftUI

/// sheet(item:) 用的包装
struct RunTarget: Identifiable {
    let url: URL
    let rel: String
    var id: String { url.path }
}

/// 运行工作区文件：带参数输入、标准输入、可累积的日志输出
@MainActor
struct RunSheet: View {
    let file: URL
    let relPath: String
    @Environment(\.dismiss) private var dismiss

    @State private var output = ""
    @State private var args = ""
    @State private var stdin = ""
    @State private var showStdin = false
    @State private var running = false

    private var ext: String { file.pathExtension.lowercased() }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollViewReader { proxy in
                    ScrollView {
                        Text(output.isEmpty ? "点下方「运行」开始" : output)
                            .font(.system(size: 12, design: .monospaced))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                            .id("end")
                    }
                    .background(Color(red: 0.06, green: 0.07, blue: 0.09))
                    .onChange(of: output) { _, _ in
                        withAnimation { proxy.scrollTo("end", anchor: .bottom) }
                    }
                }

                Divider()

                VStack(spacing: 8) {
                    if ext != "sh" {
                        HStack(spacing: 8) {
                            Text("参数")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .frame(width: 32, alignment: .leading)
                            TextField(ext == "py" ? "如 1+2*3" : "命令行参数", text: $args)
                                .font(.system(size: 12, design: .monospaced))
                                .textFieldStyle(.roundedBorder)
                                .autocorrectionDisabled()
                                .textInputAutocapitalization(.never)
                        }
                    }

                    if showStdin {
                        TextEditor(text: $stdin)
                            .font(.system(size: 12, design: .monospaced))
                            .frame(height: 72)
                            .padding(4)
                            .overlay {
                                RoundedRectangle(cornerRadius: 8)
                                    .stroke(Color.secondary.opacity(0.28))
                            }
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                    }

                    HStack(spacing: 10) {
                        if ext == "py" {
                            Button(showStdin ? "收起标准输入" : "标准输入") {
                                showStdin.toggle()
                            }
                            .buttonStyle(.bordered)
                            .font(.footnote)
                        }
                        Spacer()
                        Button {
                            Task { await run() }
                        } label: {
                            Label(running ? "运行中" : "运行",
                                  systemImage: running ? "hourglass" : "play.fill")
                                .font(.footnote)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(running || ext == "html" || ext == "css" || ext == "md")
                    }
                }
                .padding(12)
                .background(.bar)
            }
            .navigationTitle(file.lastPathComponent)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
            .task {
                output = ""
                await run()
            }
        }
    }

    private func run() async {
        guard let code = try? String(contentsOf: file, encoding: .utf8) else {
            output = "无法读取 \(file.lastPathComponent)"
            return
        }
        running = true
        output = "运行中…"

        let argv = args.split(separator: " ").map(String.init)
        var out = ""

        switch ext {
        case "py":
            out = await PythonRunner.shared.run(code, argv: argv, stdin: stdin)

        case "js":
            let payload: [String: Any] = ["code": code]
            let json = (try? JSONSerialization.data(withJSONObject: payload))
                .flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
            out = await ToolRunner.shared.run(name: "js_eval", arguments: json)

        case "sh":
            out = await Console.shared.exec("sh \(relPath)")

        case "html", "css", "md":
            out = "这类文件请用「预览」查看效果，不是脚本。"

        default:
            out = "不支持直接运行 .\(ext) 文件"
        }

        output = out.isEmpty ? "(无输出)" : out
        running = false
    }
}
