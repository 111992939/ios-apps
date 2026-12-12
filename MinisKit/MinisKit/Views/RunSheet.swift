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
    @State private var finished = false

    private var ext: String { file.pathExtension.lowercased() }

    /// 程序里是否有 input()，有的话必须预填标准输入
    private var source: String {
        (try? String(contentsOf: file, encoding: .utf8)) ?? ""
    }
    private var needsInput: Bool {
        source.contains("input(") || source.contains("sys.stdin")
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // 输出区
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(output.isEmpty ? "点右下角「运行」开始" : output)
                                .font(.system(size: 12, design: .monospaced))
                                .lineSpacing(3)
                                .foregroundStyle(Color(red: 0.84, green: 0.88, blue: 0.92))
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 16)
                                .padding(.top, 14)
                                .padding(.bottom, 20)
                            Color.clear.frame(height: 1).id("end")
                        }
                    }
                    .background(Color(red: 0.055, green: 0.063, blue: 0.086))
                    .onChange(of: output) { _, _ in
                        withAnimation { proxy.scrollTo("end", anchor: .bottom) }
                    }
                }

                // 参数 + 运行
                HStack(spacing: 10) {
                    if ext == "py" {
                        Button {
                            showStdin = true
                        } label: {
                            Image(systemName: stdin.isEmpty ? "keyboard" : "keyboard.fill")
                                .font(.system(size: 15))
                                .foregroundStyle(stdin.isEmpty
                                                 ? Color.secondary
                                                 : Color.accentColor)
                                .frame(width: 40, height: 36)
                                .background(Color(.secondarySystemBackground),
                                            in: RoundedRectangle(cornerRadius: 10))
                        }
                        .buttonStyle(.plain)
                    }

                    HStack(spacing: 6) {
                        Image(systemName: "text.append")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                        TextField(ext == "py" ? "参数，如 1+2*3" : "命令行参数",
                                  text: $args)
                            .font(.system(size: 12, design: .monospaced))
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(Color(.secondarySystemBackground),
                                in: RoundedRectangle(cornerRadius: 10))

                    Button {
                        Task { await run() }
                    } label: {
                        Image(systemName: running ? "hourglass" : "play.fill")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 40, height: 36)
                            .background(running ? Color.gray : Color.accentColor,
                                        in: RoundedRectangle(cornerRadius: 10))
                    }
                    .disabled(running || ext == "html" || ext == "css" || ext == "md")
                }
                .padding(.horizontal, 14)
                .padding(.top, 10)
                .padding(.bottom, 8)
                .background(.bar)
            }
            .navigationTitle(file.lastPathComponent)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(running ? Color.orange
                                  : (finished ? Color.green : Color.secondary.opacity(0.4)))
                            .frame(width: 6, height: 6)
                        Text(running ? "运行中" : (finished ? "完成" : "待运行"))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        if ext == "py" {
                            Button {
                                showStdin = true
                            } label: {
                                Label("标准输入", systemImage: "keyboard")
                            }
                        }
                        Button {
                            UIPasteboard.general.string = output
                        } label: {
                            Label("复制输出", systemImage: "doc.on.doc")
                        }
                        Button {
                            Task { await run() }
                        } label: {
                            Label("重新运行", systemImage: "arrow.clockwise")
                        }
                        Divider()
                        Button("完成") { dismiss() }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
            .sheet(isPresented: $showStdin) {
                stdinSheet
            }
            .task {
                guard output.isEmpty else { return }
                if needsInput && stdin.isEmpty {
                    output = "这个程序会读取输入（input）。\n\n先在右上角菜单 →「标准输入」里按行填好，再点运行。\n否则 input() 会立刻读到结尾，程序就结束了。"
                    return
                }
                await run()
            }
        }
    }

    private var stdinSheet: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 10) {
                Text("喂给 input() 的内容，按行读取")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                TextEditor(text: $stdin)
                    .font(.system(size: 13, design: .monospaced))
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .padding(6)
                    .overlay {
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(Color.secondary.opacity(0.25))
                    }
                Spacer(minLength: 0)
            }
            .padding(16)
            .navigationTitle("标准输入")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { showStdin = false }
                        .fontWeight(.medium)
                }
            }
        }
        .presentationDetents([.medium])
    }

    private func run() async {
        if ext == "py" && needsInput && stdin.isEmpty {
            showStdin = true
            output = "先填「标准输入」，然后点运行。"
            return
        }
        guard let code = try? String(contentsOf: file, encoding: .utf8) else {
            output = "无法读取 \(file.lastPathComponent)"
            return
        }
        running = true
        finished = false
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
        finished = true
    }
}
