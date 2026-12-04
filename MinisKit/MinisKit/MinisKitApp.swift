import SwiftUI

@main
@MainActor
struct MinisKitApp: App {
    @StateObject private var ai = AppState.shared
    @StateObject private var sideload = SideloadStore.shared
    @Environment(\.scenePhase) private var phase

    init() {
        RenewalScheduler.register()
        let on = UserDefaults.standard.object(forKey: "pref.keepAlive") as? Bool ?? false
        if on {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                KeepAlive.shared.start()
            }
        }
    }

    var body: some Scene {
        WindowGroup {
            RootTabView()
                .environmentObject(ai)
                .environmentObject(sideload)
                .tint(.accentColor)
                .onChange(of: phase) { _, p in
                    if p == .active {
                        Task { await RenewalScheduler.checkOnForeground() }
                    } else if p == .background {
                        RenewalScheduler.scheduleNext()
                        AppState.shared.saveMessages()
                        KeepAlive.shared.extendOnBackground()
                    }
                }
                .onOpenURL { handleIncoming($0) }
        }
    }

    /// 从「文件」App 或分享菜单打开 IPA / 证书
    private func handleIncoming(_ url: URL) {
        let ext = url.pathExtension.lowercased()
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        let store = SideloadStore.shared
        let name = url.deletingPathExtension().lastPathComponent

        switch ext {
        case "ipa":
            do {
                let (info, _) = try store.importIPA(from: url)
                store.log(.success, "已接收 \(info.name)，去「侧载」页点安装")
            } catch {
                store.log(.error, error.localizedDescription)
            }

        case "p12", "pfx":
            guard let d = try? Data(contentsOf: url) else {
                store.log(.error, "读取 p12 失败")
                return
            }
            do {
                try store.addProfile(p12: d, provision: nil, name: name)
                store.log(.info, "接着导入 .mobileprovision 完成配对")
            } catch {
                store.log(.error, error.localizedDescription)
            }

        case "mobileprovision", "provisionprofile":
            guard let d = try? Data(contentsOf: url) else {
                store.log(.error, "读取描述文件失败")
                return
            }
            do {
                try store.addProfile(p12: nil, provision: d, name: name)
            } catch {
                store.log(.error, error.localizedDescription)
            }

        default:
            break
        }
    }
}

@MainActor
/// iOS 26 用系统液态玻璃；低版本用毛玻璃兜底
struct TabBarGlass: ViewModifier {
    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
        } else {
            content
                .toolbarBackground(.ultraThinMaterial, for: .tabBar)
                .toolbarBackground(.visible, for: .tabBar)
        }
    }
}

struct RootTabView: View {
    @State private var tab = 0
    @StateObject private var browser = BrowserBus.shared
    @StateObject private var prefs = Prefs.shared
    @StateObject private var ask = AskBus.shared
    @StateObject private var share = ShareBus.shared
    @StateObject private var wallpaper = Wallpaper.shared

    enum ActiveSheet: Identifiable {
        case ask(AskBus.Question)
        case share(URL)
        case browser

        var id: String {
            switch self {
            case .ask(let q):   return "ask-\(q.id.uuidString)"
            case .share(let u): return "share-\(u.lastPathComponent)"
            case .browser:      return "browser"
            }
        }
    }

    /// 三个来源合并成一个 sheet，避免多个 .sheet 互相抢占
    private var activeSheet: Binding<ActiveSheet?> {
        Binding(
            get: {
                if let q = ask.pending { return .ask(q) }
                if let s = share.item { return .share(s.url) }
                if browser.isOpen { return .browser }
                return nil
            },
            set: { v in
                guard v == nil else { return }
                if ask.pending != nil { ask.cancel() }
                share.item = nil
                browser.isOpen = false
            }
        )
    }

    var body: some View {
        TabView(selection: $tab) {
            NavigationStack { ChatView() }
                .tabItem { Label("对话", systemImage: "bubble.left.and.bubble.right.fill") }
                .tag(0)

            NavigationStack { TasksView() }
                .tabItem { Label("任务", systemImage: "square.stack.3d.up.fill") }
                .tag(1)

            NavigationStack { ConsoleView() }
                .tabItem { Label("控制台", systemImage: "terminal.fill") }
                .tag(2)

            NavigationStack { EditorView() }
                .tabItem {
                    Label("代码", systemImage: "chevron.left.forwardslash.chevron.right")
                }
                .tag(3)

            NavigationStack { LibraryView() }
                .tabItem { Label("侧载", systemImage: "shippingbox.fill") }
                .tag(4)
        }
        .tint(wallpaper.image == nil ? Color.accentColor : wallpaper.accent)
        .onAppear { Wallpaper.shared.load() }
        .modifier(TabBarGlass())
        .preferredColorScheme(prefs.colorScheme)
        .sheet(item: activeSheet) { item in
            switch item {
            case .ask(let q):
                AskCard(q: q)
            case .share(let url):
                ShareSheet(url: url)
            case .browser:
                WebSheet()
            }
        }
    }
}

// MARK: - 设置总入口

@MainActor
struct SettingsHubView: View {
    @EnvironmentObject var ai: AppState
    @EnvironmentObject var sideload: SideloadStore

    var body: some View {
        List {
            Section {
                NavigationLink {
                    SettingsView()
                } label: {
                    HStack(spacing: 12) {
                        icon("brain.head.profile", .purple)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("模型与密钥")
                            Text(ai.current.map { "\($0.name) · \($0.model)" }
                                 ?? "未配置")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            } header: {
                Text("AI")
            }

            Section {
                NavigationLink {
                    CodecToolView()
                } label: {
                    HStack(spacing: 12) {
                        icon("curlybraces.square.fill", .blue)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("编码工具箱")
                            Text("Base64 · URL · Hex · JWT · 时间戳")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }

                NavigationLink {
                    RegexToolView()
                } label: {
                    HStack(spacing: 12) {
                        icon("textformat.abc", .orange)
                        Text("正则测试")
                    }
                }

                NavigationLink {
                    MockServerView()
                } label: {
                    HStack(spacing: 12) {
                        icon("server.rack", .green)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Mock 服务")
                            Text("本地起接口，前端直接调")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }

                NavigationLink {
                    ResponsivePreviewView()
                } label: {
                    HStack(spacing: 12) {
                        icon("rectangle.on.rectangle", .pink)
                        Text("响应式预览")
                    }
                }

                NavigationLink {
                    PluginsView()
                } label: {
                    HStack(spacing: 12) {
                        icon("puzzlepiece.extension.fill", .purple)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("插件")
                            Text("\(PluginStore.shared.plugins.count) 个 · \(PluginRegistry.specs.count) 个工具")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }

                NavigationLink {
                    UsageView()
                } label: {
                    HStack(spacing: 12) {
                        icon("chart.bar.fill", .teal)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Token 用量")
                            Text("\(TokenStats.shared.total.total) tokens")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }

                NavigationLink {
                    PreferencesView()
                } label: {
                    HStack(spacing: 12) {
                        icon("slider.horizontal.3", .blue)
                        Text("偏好设置")
                    }
                }

                NavigationLink {
                    StorageView()
                } label: {
                    HStack(spacing: 12) {
                        icon("externaldrive.fill", .gray)
                        Text("存储与清理")
                    }
                }

                NavigationLink {
                    LogView()
                } label: {
                    HStack(spacing: 12) {
                        icon("text.alignleft", .orange)
                        Text("运行日志")
                        Spacer()
                        Text("\(sideload.logs.count)")
                            .foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("侧载")
            }

            Section("关于") {
                row("工具", "\(ToolRunner.specs.count) 个")
                row("控制台", "\(Console.shared.history.count > 0 ? "内置 · 已用" : "内置")")
                row("证书有效期", "7 天")
                row("版本", Bundle.main.infoDictionary?["CFBundleShortVersionString"]
                    as? String ?? "1.0")
                row("依赖", "无第三方")
            }
        }
        .navigationTitle("设置")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func icon(_ name: String, _ color: Color) -> some View {
        Image(systemName: name)
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 28, height: 28)
            .background(color, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
    }

    private func row(_ k: String, _ v: String) -> some View {
        HStack {
            Text(k)
            Spacer()
            Text(v).foregroundStyle(.secondary)
        }
    }
}
