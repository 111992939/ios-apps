import SwiftUI

/// macOS 风格桌面：菜单栏 + 桌面窗口（可拖动）+ Dock + 可收起侧栏
@MainActor
struct MacShell: View {
    @EnvironmentObject private var st: AppState
    @StateObject private var shell = ShellState.shared

    @State private var showSidebar = true
    @State private var activeWindow: AppWindow.Kind = .chat
    @State private var decorName: String = ""

    /// 观赏性应用（点了只是看）
    private let decorApps: [(name: String, icon: String, color: Color)] = [
        ("访达", "face.smiling", .blue),
        ("Safari", "safari.fill", .cyan),
        ("邮件", "envelope.fill", .blue),
        ("日历", "calendar", .red),
        ("照片", "photo.fill", .orange),
        ("废纸篓", "trash.fill", .gray)
    ]
    @State private var windowPos: CGPoint = .zero
    @State private var dragging = false

    var body: some View {
        GeometryReader { geo in
            ZStack {
                // 桌面背景（渐变 + 圆点）
                desktopBackground

                // 侧栏（可收起）
                if showSidebar {
                    HStack(spacing: 0) {
                        sidebar
                        Spacer()
                    }
                    .transition(.move(edge: .leading))
                }

                // 桌面图标（点击打开）
                desktopIcons(size: geo.size)

                // 窗口
                windowLayer(size: geo.size)

                // 菜单栏
                VStack(spacing: 0) {
                    menuBar
                    Spacer()
                    dock
                }

                // 侧栏开关
                VStack {
                    Spacer()
                    HStack {
                        Button {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                showSidebar.toggle()
                            }
                        } label: {
                            Image(systemName: showSidebar
                                  ? "chevron.left.circle.fill" : "chevron.right.circle.fill")
                                .font(.system(size: 22))
                                .foregroundStyle(.white.opacity(0.85))
                                .shadow(radius: 2)
                        }
                        .buttonStyle(.plain)
                        .padding(.leading, 8)
                        .padding(.bottom, 54)
                        Spacer()
                    }
                }
            }
        }
        .ignoresSafeArea(.keyboard, edges: .bottom)
    }

    /// 桌面图标：像 Windows/macOS 桌面一样点开窗口
    private func desktopIcons(size: CGSize) -> some View {
        let cols = [AppWindow.Kind.chat, .engine, .python, .settings, .plugins, .market]
        return VStack(alignment: .leading, spacing: 14) {
            ForEach(0..<cols.count, id: \.self) { i in
                let k = cols[i]
                Button {
                    activeWindow = k
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: iconFor(k))
                            .font(.system(size: 22))
                            .foregroundStyle(.white)
                            .frame(width: 44, height: 44)
                            .background(colorFor(k).gradient,
                                        in: RoundedRectangle(cornerRadius: 11))
                            .shadow(color: .black.opacity(0.35), radius: 3, y: 2)
                        Text(labelFor(k))
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(.white)
                            .shadow(color: .black.opacity(0.6), radius: 2)
                    }
                }
                .buttonStyle(.plain)
            }

            Divider().frame(width: 40).overlay(Color.white.opacity(0.25))

            ForEach(0..<decorApps.count, id: \.self) { i in
                let a = decorApps[i]
                Button {
                    decorName = a.name
                    activeWindow = .decor
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: a.icon)
                            .font(.system(size: 18))
                            .foregroundStyle(.white)
                            .frame(width: 36, height: 36)
                            .background(a.color.gradient,
                                        in: RoundedRectangle(cornerRadius: 9))
                            .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
                        Text(a.name)
                            .font(.system(size: 8))
                            .foregroundStyle(.white.opacity(0.9))
                            .shadow(color: .black.opacity(0.5), radius: 2)
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .position(x: size.width - 52, y: size.height / 2 - 20)
    }

    private func iconFor(_ k: AppWindow.Kind) -> String {
        switch k {
        case .chat:     return "bubble.left.and.bubble.right.fill"
        case .engine:   return "cpu.fill"
        case .python:   return "chevron.left.forwardslash.chevron.right"
        case .settings: return "gearshape.fill"
        case .plugins:  return "puzzlepiece.extension.fill"
        case .market:   return "shippingbox.fill"
        case .decor:    return "app.fill"
        }
    }

    private func colorFor(_ k: AppWindow.Kind) -> Color {
        switch k {
        case .chat:     return .blue
        case .engine:   return .teal
        case .python:   return .green
        case .settings: return .gray
        case .plugins:  return .purple
        case .market:   return .orange
        case .decor:    return .gray
        }
    }

    private func labelFor(_ k: AppWindow.Kind) -> String {
        switch k {
        case .chat:     return "对话"
        case .engine:   return "引擎"
        case .python:   return "Python"
        case .settings: return "设置"
        case .plugins:  return "插件"
        case .market:   return "市场"
        case .decor:    return decorName
        }
    }

    // MARK: 桌面背景

    private var desktopBackground: some View {
        ZStack {
            LinearGradient(
                colors: [Color(red: 0.13, green: 0.20, blue: 0.36),
                         Color(red: 0.30, green: 0.38, blue: 0.55),
                         Color(red: 0.45, green: 0.42, blue: 0.60)],
                startPoint: .topLeading, endPoint: .bottomTrailing)
            // 一点光斑
            Circle()
                .fill(Color.white.opacity(0.06))
                .frame(width: 420)
                .blur(radius: 60)
                .offset(x: -180, y: -120)
        }
        .ignoresSafeArea()
    }

    // MARK: 菜单栏

    private var menuBar: some View {
        HStack(spacing: 14) {
            Text("").frame(width: 0)
            // 苹果 → 红黄绿（左边留出安全区）
            HStack(spacing: 7) {
                Circle().fill(Color(red: 1.0, green: 0.37, blue: 0.34)).frame(width: 12, height: 12)
                Circle().fill(Color(red: 1.0, green: 0.74, blue: 0.18)).frame(width: 12, height: 12)
                Circle().fill(Color(red: 0.16, green: 0.80, blue: 0.25)).frame(width: 12, height: 12)
            }

            Text("Lumo")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)

            // 装饰性菜单
            ForEach(["文件", "编辑", "查看", "窗口", "帮助"], id: \.self) { t in
                Text(t)
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.85))
            }

            Spacer()

            Text(st.conversations.first { $0.id == st.currentID }?.title ?? "新对话")
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.7))
                .lineLimit(1)

            Spacer()

            // 右侧状态
            HStack(spacing: 10) {
                Image(systemName: "wifi")
                Image(systemName: "battery.75")
                Text(Date().formatted(.dateTime.hour().minute()))
                    .font(.system(size: 12, design: .monospaced))
            }
            .font(.system(size: 12))
            .foregroundStyle(.white.opacity(0.85))
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
        .padding(.bottom, 5)
        .background(Color.black.opacity(0.18))
    }

    // MARK: 侧栏

    private var sidebar: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Finder")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.85))
                Spacer()
                Button {
                    st.newConversation()
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)

            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(st.conversations.prefix(40)) { c in
                        Button {
                            st.switchTo(c.id)
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: c.isPinned ? "pin.fill" : "bubble.left")
                                    .font(.system(size: 10))
                                    .foregroundStyle(c.isPinned ? .yellow : .white.opacity(0.6))
                                    .frame(width: 14)
                                Text(c.title)
                                    .font(.system(size: 12))
                                    .lineLimit(1)
                                    .foregroundStyle(.white)
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(
                                c.id == st.currentID
                                ? Color.white.opacity(0.18)
                                : Color.clear,
                                in: RoundedRectangle(cornerRadius: 6))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 6)
                .padding(.bottom, 60)
            }
        }
        .frame(width: 210)
        .background(.ultraThinMaterial, in: Rectangle())
        .environment(\.colorScheme, .dark)
    }

    // MARK: 窗口

    @ViewBuilder
    private func windowLayer(size: CGSize) -> some View {
        let w = size.width - (showSidebar ? 210 : 0) - 40
        let h = size.height - 60

        VStack(spacing: 0) {
            // 标题栏
            HStack(spacing: 7) {
                Circle().fill(Color(red: 1.0, green: 0.37, blue: 0.34)).frame(width: 10, height: 10)
                Circle().fill(Color(red: 1.0, green: 0.74, blue: 0.18)).frame(width: 10, height: 10)
                Circle().fill(Color(red: 0.16, green: 0.80, blue: 0.25)).frame(width: 10, height: 10)

                Spacer()

                Text(windowTitle)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.primary)

                Spacer()

                Button {
                    activeWindow = .chat
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Color.gray.opacity(0.12))

            Divider()

            // 内容
            content(for: activeWindow)
        }
        .frame(width: w, height: max(220, h))
        .background(Color(.systemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(Color.black.opacity(0.15), lineWidth: 0.5)
        }
        .shadow(color: .black.opacity(0.35), radius: 18, x: 0, y: 8)
        .offset(x: showSidebar ? 110 : 0, y: 14)
    }

    private var windowTitle: String {
        switch activeWindow {
        case .chat:     return st.conversations.first { $0.id == st.currentID }?.title ?? "对话"
        case .engine:   return "本机引擎"
        case .settings: return "设置"
        case .python:   return "Python"
        case .plugins:  return "插件"
        case .market:   return "DSH 市场"
        case .decor:    return decorName.isEmpty ? "应用" : decorName
        }
    }

    @ViewBuilder
    private func content(for k: AppWindow.Kind) -> some View {
        switch k {
        case .chat:     NavigationStack { ChatView() }
        case .engine:   NavigationStack { EngineView() }
        case .settings: NavigationStack { SettingsHubView() }
        case .python:   NavigationStack { PythonREPLView() }
        case .plugins:  NavigationStack { PluginsView() }
        case .market:   NavigationStack { DSHMarketView() }
        case .decor:    decorView
        }
    }

    /// 观赏性窗口：不是真应用，只是桌面上的一部分
    private var decorView: some View {
        VStack(spacing: 12) {
            Spacer()
            Image(systemName: decorApps.first { $0.name == decorName }?.icon ?? "app.fill")
                .font(.system(size: 42))
                .foregroundStyle(.secondary)
            Text(decorName.isEmpty ? "应用" : decorName)
                .font(.system(size: 18, weight: .semibold))
            Text("这是桌面装饰，不是真的应用")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.secondarySystemBackground))
    }

    // MARK: Dock

    private var dock: some View {
        HStack(spacing: 12) {
            dockIcon("对话", "bubble.left.and.bubble.right.fill", .blue, activeWindow == .chat) {
                activeWindow = .chat
            }
            dockIcon("引擎", "cpu.fill", .teal, activeWindow == .engine) {
                activeWindow = .engine
            }
            dockIcon("Python", "chevron.left.forwardslash.chevron.right", .green,
                     activeWindow == .python) {
                activeWindow = .python
            }
            dockIcon("设置", "gearshape.fill", .gray, activeWindow == .settings) {
                activeWindow = .settings
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial,
                    in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.white.opacity(0.25), lineWidth: 0.5)
        }
        .padding(.bottom, 8)
    }

    private func dockIcon(_ title: String, _ icon: String, _ color: Color,
                          _ active: Bool, _ tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            VStack(spacing: 3) {
                Image(systemName: icon)
                    .font(.system(size: 16))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .background(color.gradient, in: RoundedRectangle(cornerRadius: 9))
                Text(title)
                    .font(.system(size: 8))
                    .foregroundStyle(.white.opacity(0.8))
            }
            .opacity(active ? 1 : 0.85)
            .scaleEffect(active ? 1.06 : 1)
        }
        .buttonStyle(.plain)
    }
}

/// 桌面上能打开的窗口类型
enum AppWindow {
    enum Kind { case chat, engine, settings, python, plugins, market, decor }
}

/// 外壳共享状态
@MainActor
final class ShellState: ObservableObject {
    static let shared = ShellState()
    @Published var showSettings = false
}
