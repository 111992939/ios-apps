import SwiftUI

/// 从工作区（work/）里挑文件加进对话
@MainActor
struct WorkFilePicker: View {
    var onPick: (URL) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var files: [URL] = []
    @State private var filter = ""

    private var shown: [URL] {
        filter.isEmpty ? files
            : files.filter { $0.lastPathComponent.localizedCaseInsensitiveContains(filter) }
    }

    var body: some View {
        NavigationStack {
            Group {
                if files.isEmpty {
                    ContentUnavailableView(
                        "工作区是空的",
                        systemImage: "folder",
                        description: Text("让 AI 生成文件后，这里就会出现"))
                } else {
                    List(shown, id: \.self) { f in
                        Button {
                            onPick(f)
                            dismiss()
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: icon(f))
                                    .font(.system(size: 13))
                                    .foregroundStyle(tint(f))
                                    .frame(width: 20)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(f.lastPathComponent)
                                        .font(.system(size: 13, design: .monospaced))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    Text(rel(f))
                                        .font(.system(size: 10))
                                        .foregroundStyle(.tertiary)
                                        .lineLimit(1)
                                }
                                Spacer()
                                if let s = size(f) {
                                    Text(s)
                                        .font(.system(size: 10))
                                        .foregroundStyle(.tertiary)
                                }
                            }
                        }
                    }
                    .searchable(text: $filter, prompt: "搜索文件")
                }
            }
            .navigationTitle("工作区")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("取消") { dismiss() }
                }
            }
            .onAppear(perform: scan)
        }
    }

    // MARK: 扫描

    private func scan() {
        let root = ToolRunnerWorkRoot.url
        var out: [URL] = []
        guard let en = FileManager.default.enumerator(
            at: root, includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey]
        ) else { files = []; return }

        for case let u as URL in en {
            let isDir = (try? u.resourceValues(forKeys: [.isDirectoryKey]))?
                .isDirectory ?? false
            if !isDir { out.append(u) }
            if out.count > 500 { break }
        }
        files = out.sorted { rel($0) < rel($1) }
    }

    private func rel(_ u: URL) -> String {
        let base = ToolRunnerWorkRoot.url.path
        guard u.path.hasPrefix(base) else { return u.path }
        let s = String(u.path.dropFirst(base.count))
        return s.isEmpty ? "/" : String(s.dropFirst())
    }

    private func size(_ u: URL) -> String? {
        guard let n = (try? u.resourceValues(forKeys: [.fileSizeKey]))?.fileSize
        else { return nil }
        return n > 1024 ? String(format: "%.1fK", Double(n) / 1024) : "\(n)B"
    }

    private func icon(_ u: URL) -> String {
        switch u.pathExtension.lowercased() {
        case "ipa": return "shippingbox.fill"
        case "html", "htm": return "chevron.left.forwardslash.chevron.right"
        case "md", "txt": return "doc.text"
        case "json": return "curlybraces"
        case "py": return "terminal"
        case "js": return "curlybraces.square"
        case "png", "jpg", "jpeg", "webp": return "photo"
        case "css": return "paintbrush"
        default: return "doc"
        }
    }

    private func tint(_ u: URL) -> Color {
        switch u.pathExtension.lowercased() {
        case "ipa": return .purple
        case "html", "htm": return .orange
        case "json": return .green
        case "py": return .blue
        case "png", "jpg", "jpeg", "webp": return .pink
        default: return .secondary
        }
    }
}
