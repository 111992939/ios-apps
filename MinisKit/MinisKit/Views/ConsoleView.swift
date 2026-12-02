import SwiftUI

@MainActor
struct ConsoleView: View {
    @StateObject private var con = Console.shared
    @State private var input = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(con.lines) { l in
                            Text(l.text.isEmpty ? " " : l.text)
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(color(l.kind))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .textSelection(.enabled)
                                .id(l.id)
                        }
                        Color.clear.frame(height: 1).id("end")
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                }
                .onChange(of: con.lines.count) { _, _ in
                    withAnimation { proxy.scrollTo("end", anchor: .bottom) }
                }
            }

            Divider()

            HStack(spacing: 6) {
                Text(con.cwd)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(.tint)
                    .lineLimit(1)
                Text("$").font(.system(size: 12, design: .monospaced)).foregroundStyle(.secondary)
                TextField("命令…", text: $input)
                    .font(.system(size: 13, design: .monospaced))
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
            .background(.bar)
        }
        .navigationTitle("控制台")
        .navigationBarTitleDisplayMode(.inline)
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
        case .input:  return .primary
        case .output: return .primary.opacity(0.85)
        case .error:  return .red
        }
    }

    private func submit(_ con: Console) {
        let cmd = input.trimmingCharacters(in: .whitespaces)
        guard !cmd.isEmpty else { return }
        input = ""
        con.append(.input, "\(con.cwd) $ \(cmd)")
        Task {
            let out = await con.exec(cmd)
            if !out.isEmpty { con.append(.output, out) }
        }
    }
}
