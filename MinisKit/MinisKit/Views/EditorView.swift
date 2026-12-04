import SwiftUI

/// 工作区文件树
struct FileNode: Identifiable {
    let id = UUID()
    let url: URL
    let isDir: Bool
    var children: [FileNode] = []
}

/// 编辑器：浏览沙盒 work 目录、编辑源码、实时预览
struct EditorView: View {
    @State private var nodes: [FileNode] = []
    @State private var currentPath: String?
    @State private var text = ""
    @State private var dirty = false
    @State private var showPreview = false
    @State private var previewSrc: WebView.Source = .html("")
    @State private var previewTitle = ""
    @State private var showNewFile = false
    @State private var newName = ""
    @State private var showBrowser = false
    @State private var showAPI = false
    @AppStorage("pref.codeFont") private var codeFont: Double = 12.5
    @State private var runOutput: String?
    @State private var runTitle = ""
    @State private var running = false

    var body: some View {
        Group {
            List {
                Section {
                    if nodes.isEmpty {
                        Text("工作区为空").foregroundStyle(.secondary)
                    }
                    ForEach(nodes) { n in row(n, depth: 0) }
                } header: {
                    HStack {
                        Text("work/")
                        Spacer()
                        Button {
                            newName = ""; showNewFile = true
                        } label: { Image(systemName: "plus") }
                    }
                }

                if currentPath != nil {
                    Section("编辑：\(currentPath!)") {
                        TextEditor(text: $text)
                            .font(.system(size: codeFont, design: .monospaced))
                            .frame(minHeight: 320)
                            .scrollContentBackground(.hidden)
                            .padding(6)
                            .background(Color(.secondarySystemBackground),
                                        in: RoundedRectangle(cornerRadius: 10,
                                                             style: .continuous))
                            .onChange(of: text) { _, _ in dirty = true }
                    }
                }
            }
            .navigationTitle("代码")
            .toolbar {
                KeyboardDoneBar { dismissKeyboard() }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            save()
                        } label: { Label("保存", systemImage: "square.and.arrow.down") }
                        Button {
                            preview()
                        } label: { Label("预览", systemImage: "safari") }
                        Button {
                            showBrowser = true
                        } label: { Label("浏览器", systemImage: "globe") }
                        Button {
                            showAPI = true
                        } label: { Label("API 调试", systemImage: "network") }
                        Button {
                            if let f = PreviewKit.formatJSON(text) {
                                text = f
                                dirty = true
                            }
                        } label: {
                            Label("格式化 JSON", systemImage: "text.alignleft")
                        }
                        Button {
                            UIPasteboard.general.string = text
                        } label: {
                            Label("复制全文", systemImage: "doc.on.doc")
                        }
                        Divider()
                        Button {
                            reload()
                        } label: { Label("重新读取", systemImage: "arrow.clockwise") }
                        if let p = currentPath {
                            Button(role: .destructive) {
                                deleteFile(p)
                            } label: {
                                Label("删除此文件", systemImage: "trash")
                            }
                        }
                    } label: { Image(systemName: "ellipsis.circle") }
                }
            }
            .onAppear(perform: reload)
            .sheet(isPresented: Binding(
                get: { runOutput != nil },
                set: { if !$0 { runOutput = nil } })) {
                NavigationStack {
                    ScrollView {
                        Text(runOutput ?? "")
                            .font(.system(size: 11.5, design: .monospaced))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding()
                    }
                    .navigationTitle(runTitle)
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("完成") { runOutput = nil }
                        }
                    }
                    .overlay {
                        if running { ProgressView().scaleEffect(1.2) }
                    }
                }
            }
            .sheet(isPresented: $showPreview) {
                PreviewSheet(source: previewSrc, title: previewTitle)
            }
            .fullScreenCover(isPresented: $showAPI) {
                APIDebugView()
            }
            .fullScreenCover(isPresented: $showBrowser) {
                NavigationStack {
                    BrowserView()
                        .toolbar {
                            ToolbarItem(placement: .topBarTrailing) {
                                Button("完成") { showBrowser = false }
                            }
                        }
                }
            }
            .alert("新建文件", isPresented: $showNewFile) {
                TextField("index.html", text: $newName)
                Button("创建") { createFile() }
                Button("取消", role: .cancel) {}
            }
        }
    }

    // MARK: 行

    private func row(_ n: FileNode, depth: Int) -> AnyView {
        if n.isDir {
            return AnyView(
                DisclosureGroup {
                    AnyView(ForEach(n.children) { c in
                        self.row(c, depth: depth + 1)
                    })
                } label: {
                    Label(n.url.lastPathComponent, systemImage: "folder")
                }
            )
        }
        return AnyView(
            Button {
                open(n.url)
            } label: {
                HStack {
                    Label(n.url.lastPathComponent, systemImage: icon(n.url))
                        .font(.system(.body, design: .monospaced))
                    Spacer()
                    if currentPath == rel(n.url) {
                        Image(systemName: "checkmark").foregroundStyle(.tint)
                    }
                }
            }
            .buttonStyle(.plain)
            .contextMenu {
                Button {
                    previewFile(n.url)
                } label: {
                    Label("预览", systemImage: "eye")
                }
                if canRun(n.url) {
                    Button {
                        runFile(n.url)
                    } label: {
                        Label("运行", systemImage: "play.fill")
                    }
                }
                Button {
                    ShareBus.shared.share(n.url)
                } label: {
                    Label("分享", systemImage: "square.and.arrow.up")
                }
                Divider()
                Button(role: .destructive) {
                    try? FileManager.default.removeItem(at: n.url)
                    reload()
                } label: {
                    Label("删除", systemImage: "trash")
                }
            }
        )
    }

    private func icon(_ u: URL) -> String {
        switch u.pathExtension.lowercased() {
        case "html", "htm": return "chevron.left.forwardslash.chevron.right"
        case "js":  return "curlybraces"
        case "css": return "paintbrush"
        case "json", "md", "txt": return "doc.text"
        default: return "doc"
        }
    }

    // MARK: 运行

    private func canRun(_ u: URL) -> Bool {
        ["py", "sh", "js"].contains(u.pathExtension.lowercased())
    }

    private func previewFile(_ u: URL) {
        currentPath = rel(u)
        text = (try? String(contentsOf: u, encoding: .utf8)) ?? ""
        previewSrc = PreviewKit.source(for: currentPath ?? "", text: text)
        previewTitle = u.lastPathComponent
        showPreview = true
    }

    private func runFile(_ u: URL) {
        guard let code = try? String(contentsOf: u, encoding: .utf8) else {
            runOutput = "无法读取文件"
            return
        }
        let ext = u.pathExtension.lowercased()
        runTitle = u.lastPathComponent
        runOutput = "运行中…"
        running = true

        Task { @MainActor in
            var out = ""
            switch ext {
            case "py":
                out = await PythonRunner.shared.run(code)
            case "js":
                out = await ToolRunner.shared.run(
                    name: "js_eval",
                    arguments: "{\"code\":\(Self.jsonStr(code))}")
            case "sh":
                out = await Console.shared.exec("sh \(rel(u))")
            default:
                out = "不支持的类型"
            }
            if out.isEmpty { out = "(无输出)" }
            runOutput = out
            running = false
        }
    }

    static func jsonStr(_ s: String) -> String {
        let d = (try? JSONSerialization.data(withJSONObject: [s])) ?? Data()
        let a = String(data: d, encoding: .utf8) ?? "[\"\"]"
        return String(a.dropFirst().dropLast())
    }

    // MARK: 文件操作

    private func reload() {
        nodes = scan(ToolRunnerWorkRoot.url)
    }

    private func scan(_ u: URL) -> [FileNode] {
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(
            at: u, includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]) else { return [] }

        var out: [FileNode] = []
        for i in items.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            let isDir = (try? i.resourceValues(forKeys: [.isDirectoryKey]))?
                .isDirectory ?? false
            out.append(FileNode(url: i, isDir: isDir,
                                children: isDir ? scan(i) : []))
        }
        return out
    }

    private func rel(_ u: URL) -> String {
        let base = ToolRunnerWorkRoot.url.path
        let p = u.path
        return p.hasPrefix(base) ? String(p.dropFirst(base.count)) : p
    }

    private func deleteFile(_ path: String) {
        let u = ToolRunnerWorkRoot.url.appendingPathComponent(
            path.hasPrefix("/") ? String(path.dropFirst()) : path)
        try? FileManager.default.removeItem(at: u)
        currentPath = nil
        text = ""
        dirty = false
        reload()
        SideloadStore.shared.log(.info, "已删除 \(path)")
    }

    private func open(_ u: URL) {
        currentPath = rel(u)
        text = (try? String(contentsOf: u, encoding: .utf8)) ?? "（无法读取）"
        dirty = false
    }

    private func save() {
        guard let p = currentPath else { return }
        let u = ToolRunnerWorkRoot.url.appendingPathComponent(
            p.hasPrefix("/") ? String(p.dropFirst()) : p)
        try? text.write(to: u, atomically: true, encoding: .utf8)
        dirty = false
    }

    private func preview() {
        guard let p = currentPath else { return }
        previewSrc = PreviewKit.source(for: p, text: text)
        previewTitle = (p as NSString).lastPathComponent
        showPreview = true
    }

    private func createFile() {
        guard !newName.isEmpty else { return }
        let u = ToolRunnerWorkRoot.url.appendingPathComponent(newName)
        try? FileManager.default.createDirectory(at: u.deletingLastPathComponent(),
                                                 withIntermediateDirectories: true)
        if !FileManager.default.fileExists(atPath: u.path) {
            try? "".write(to: u, atomically: true, encoding: .utf8)
        }
        reload()
        open(u)
    }
}

// MARK: - 预览

struct PreviewSheet: View {
    let source: WebView.Source
    let title: String
    @State private var loading = true
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                WebView(source: source, loading: $loading)
                if loading { ProgressView() }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}
