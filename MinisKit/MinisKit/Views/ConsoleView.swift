import SwiftUI

@MainActor
struct ConsoleView: View {
    @StateObject private var con = Console.shared
    @State private var input = ""
    @FocusState private var focused: Bool
    @AppStorage("pref.consoleFont") private var conFont: Double = 12
    @ObservedObject private var bash = BashKernel.shared

    var body: some View {
        _ = bash.ready  // 触发依赖
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(con.lines) { l in
                            Text(l.text.isEmpty ? " " : l.text)
                                .font(.system(size: conFont, design: .monospaced))
                                .foregroundStyle(color(l.kind))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .textSelection(.enabled)
                                .id(l.id)
                        }
                        Color.clear.frame(height: 1).id("end")
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                }
                .background(Color(red: 0.055, green: 0.063, blue: 0.086))
                .onChange(of: con.lines.count) { _, _ in
                    withAnimation { proxy.scrollTo("end", anchor: .bottom) }
                }
            }

            Divider()

            HStack(spacing: 6) {
                Text(con.cwd)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(Color(red: 0.49, green: 0.91, blue: 0.53))
                    .lineLimit(1)
                Text("$")
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(Color(red: 0.49, green: 0.91, blue: 0.53))
                TextField("命令…", text: $input)
                    .font(.system(size: 13, design: .monospaced))
                    .foregroundStyle(Color(red: 0.93, green: 0.95, blue: 0.96))
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .focused($focused)
                    .onSubmit { submit(con) }
                Button {
                    submit(con)
                } label: {
                    Image(systemName: "return").font(.caption)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(Color(red: 0.086, green: 0.098, blue: 0.125))
            .overlay(alignment: .top) {
                Rectangle()
                    .fill(Color.white.opacity(0.08))
                    .frame(height: 0.5)
            }
        }
        .onAppear { BashKernel.shared.boot() }
        .navigationTitle("控制台")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                HStack(spacing: 4) {
                    Circle()
                        .fill(bash.ready ? Color.green : Color.orange)
                        .frame(width: 6, height: 6)
                    Text(bash.ready ? "bash" : (bash.error != nil ? "内置" : "加载中"))
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Color(red: 0.086, green: 0.098, blue: 0.125),
                           for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Button("完成") { focused = false }
                Spacer()
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(["ls", "pwd", "cat ", "js ", "curl ", "date", "clear"],
                                id: \.self) { k in
                            Button(k.trimmingCharacters(in: .whitespaces)) {
                                if k.hasSuffix(" ") { input += k } else { input = k }
                            }
                            .font(.system(size: 12, design: .monospaced))
                        }
                    }
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button {
                        con.clear()
                    } label: { Label("清屏", systemImage: "trash") }
                    Button {
                        UIPasteboard.general.string = con.lines.map(\.text).joined(separator: "\n")
                    } label: { Label("复制全部", systemImage: "doc.on.doc") }
                } label: { Image(systemName: "ellipsis.circle") }
            }
        }
    }

    private func color(_ k: ConsoleLine.Kind) -> Color {
        switch k {
        case .input:  return Color(red: 0.49, green: 0.91, blue: 0.53)   // 亮绿
        case .output: return Color(red: 0.80, green: 0.83, blue: 0.86)   // 浅灰
        case .error:  return Color(red: 1.00, green: 0.48, blue: 0.45)   // 珊瑚红
        }
    }

    private func submit(_ con: Console) {
        let cmd = input.trimmingCharacters(in: .whitespaces)
        guard !cmd.isEmpty else { return }
        input = ""
        con.append(.input, "\(con.cwd) $ \(cmd)")
        Task {
            // 优先真 bash，未就绪则回退内置解释器
            var out = await BashKernel.shared.run(cmd)
            if out.hasPrefix("error: shell 未就绪") {
                out = await con.exec(cmd)
            }
            if !out.isEmpty { con.append(.output, out) }
        }
    }
}
