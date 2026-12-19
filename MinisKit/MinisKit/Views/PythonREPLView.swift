import SwiftUI

/// Python 交互式终端：逐行输入，变量保留，结果立刻出来
@MainActor
struct PythonREPLView: View {
    @State private var lines: [(in: String, out: String)] = []
    @State private var input = ""
    @State private var running = false
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        if lines.isEmpty {
                            Text("输入一行 Python，回车执行。变量会一直保留。\n试试：a = 1 + 2  然后  a * 10")
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(Color(white: 0.72))
                        }
                        ForEach(Array(lines.enumerated()), id: \.offset) { _, item in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(">>> " + item.in)
                                    .font(.system(size: 12, design: .monospaced))
                                    .foregroundStyle(Color(red: 0.45, green: 0.85, blue: 0.5))
                                if !item.out.isEmpty {
                                    Text(item.out)
                                        .font(.system(size: 12, design: .monospaced))
                                        .foregroundStyle(.white.opacity(0.92))
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 4)
                        }
                        Color.clear.frame(height: 1).id("end")
                    }
                    .padding(12)
                }
                .background(Color(red: 0.055, green: 0.063, blue: 0.086))
                .onChange(of: lines.count) { _, _ in
                    withAnimation { proxy.scrollTo("end", anchor: .bottom) }
                }
            }

            HStack(spacing: 8) {
                Text(">>>")
                    .font(.system(size: 13, design: .monospaced))
                    .foregroundStyle(Color(red: 0.45, green: 0.85, blue: 0.5))
                TextField("", text: $input,
                          prompt: Text("输入 Python").foregroundStyle(Color(white: 0.55)))
                    .font(.system(size: 13, design: .monospaced))
                    .foregroundStyle(.white)
                    .tint(Color(red: 0.45, green: 0.85, blue: 0.5))
                    .focused($focused)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .onSubmit { submit() }
                if running {
                    ProgressView().scaleEffect(0.6)
                } else {
                    Button("运行") { submit() }
                        .font(.system(size: 12))
                        .disabled(input.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .padding(10)
            .background(Color(red: 0.09, green: 0.10, blue: 0.13))
        }
        .preferredColorScheme(.dark)
        .navigationTitle("Python 终端")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("清空") {
                    lines.removeAll()
                }
                .font(.footnote)
            }
        }
    }

    private func submit() {
        let code = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !code.isEmpty, !running else { return }
        input = ""
        running = true

        Task {
            let out = await PythonRunner.shared.run(code, timeout: 120)
            lines.append((code, out))
            running = false
        }
    }
}
