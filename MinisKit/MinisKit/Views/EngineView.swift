import SwiftUI

/// 本机引擎：把 bash / Node / Python 收在一页，像 dsh-go 的「本机引擎」
@MainActor
struct EngineView: View {
    @State private var lines: [(cmd: String, out: String)] = []
    @State private var input = ""
    @State private var busy = false
    @ObservedObject private var node = NodeRunner.shared
    @ObservedObject private var py = PythonRunner.shared
    @ObservedObject private var bash = BashKernel.shared

    var body: some View {
        VStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 14) {
                    chip("bash", bash.ready ? "就绪" : "启动中", bash.ready)
                    chip("Node 18", node.running ? "运行中" : "空闲", !node.running)
                    chip("Python 3.12", py.state.text, py.state == .ready)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }
            .background(Color(.secondarySystemBackground))

            Divider()

            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        if lines.isEmpty {
                            Text("输入命令，回车执行。\n试试：ls  /  echo hi  /  python 1+2  /  curl https://httpbin.org/get")
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .padding(.top, 20)
                        }
                        ForEach(Array(lines.enumerated()), id: \.offset) { _, item in
                            VStack(alignment: .leading, spacing: 2) {
                                Text("$ " + item.cmd)
                                    .font(.system(size: 12, design: .monospaced))
                                    .foregroundStyle(Color(red: 0.45, green: 0.85, blue: 0.5))
                                if !item.out.isEmpty {
                                    Text(item.out)
                                        .font(.system(size: 12, design: .monospaced))
                                        .foregroundStyle(.primary)
                                        .textSelection(.enabled)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 4)
                        }
                        Color.clear.frame(height: 1).id("end")
                    }
                    .padding(12)
                }
                .onChange(of: lines.count) { _, _ in
                    withAnimation { proxy.scrollTo("end", anchor: .bottom) }
                }
            }

            HStack(spacing: 8) {
                Text("$")
                    .font(.system(size: 13, design: .monospaced))
                    .foregroundStyle(Color(red: 0.45, green: 0.85, blue: 0.5))
                TextField("输入命令", text: $input)
                    .font(.system(size: 13, design: .monospaced))
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .onSubmit { Task { await run() } }
                if busy {
                    ProgressView().scaleEffect(0.6)
                } else {
                    Button("运行") { Task { await run() } }
                        .font(.system(size: 12))
                        .disabled(input.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .padding(10)
            .background(Color(.secondarySystemBackground))
        }
        .navigationTitle("本机引擎")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("清空") { lines.removeAll() }
                    .font(.footnote)
            }
        }
        .onAppear {
            if !bash.ready { bash.boot() }
            // Python 是懒加载：打开引擎页时顺手把 Pyodide 拉起来
            Task { _ = await PythonRunner.shared.ensure() }
        }
    }

    private func chip(_ name: String, _ status: String, _ ok: Bool) -> some View {
        HStack(spacing: 5) {
            Circle()
                .fill(ok ? Color.green : Color.orange)
                .frame(width: 6, height: 6)
            Text(name).font(.system(size: 11, weight: .semibold, design: .monospaced))
            Text(status)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
        }
    }

    private func run() async {
        let cmd = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cmd.isEmpty, !busy else { return }
        input = ""
        busy = true

        var out = ""
        if cmd.hasPrefix("python ") || cmd == "python" {
            let code = String(cmd.dropFirst(7)).trimmingCharacters(in: .whitespaces)
            out = await PythonRunner.shared.run(code.isEmpty ? "print('hello')" : code)
        } else {
            out = await Console.shared.exec(cmd)
        }

        lines.append((cmd, out.isEmpty ? "(无输出)" : out))
        busy = false
    }
}
