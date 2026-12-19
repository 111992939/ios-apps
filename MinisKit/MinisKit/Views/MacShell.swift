import SwiftUI

/// macOS 桌面（干净版）：菜单栏 + 壁纸 + 桌面图标 + 窗口 + Dock
@MainActor
struct MacShell: View {
    @EnvironmentObject private var st: AppState
    @State private var showSidebar = true
    @State private var activeWindow: AppWindow.Kind = .chat
    @State private var decorName = ""
    @State private var now = Date()

    private let decorApps: [(name: String, icon: String, color: Color)] = [
        ("访达", "face.smiling.inverse", .blue),
        ("Safari", "safari.fill", .cyan),
        ("邮件", "envelope.fill", .blue),
        ("日历", "calendar", .red),
        ("照片", "photo.fill", .orange),
        ("废纸篓", "trash.fill", .gray)
    ]

    var body: some View {
        ZStack {
            wallpaper

            VStack(spacing: 0) {
                menuBar
                Spacer()
                dock
            }

            HStack {
                Spacer()
                desktopIcons
            }
            .padding(.trailing, 14)
            .padding(.top, 40)

            windowLayer

            VStack {
                Spacer()
                HStack {
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) { showSidebar.toggle() }
                    } label: {
                        Image(systemName: showSidebar
                              ? "chevron.left.circle.fill" : "chevron.right.circle.fill")
                            .font(.system(size: 22))
                            .foregroundStyle(.white.opacity(0.9))
                            .shadow(radius: 3)
                    }
                    .buttonStyle(.plain)
                    .padding(.leading, 8)
                    .padding(.bottom, 46)
                    Spacer()
                }
            }

            if showSidebar { sidebarOverlay }
        }
        .onReceive(Timer.publish(every: 20, on: .main, in: .common).autoconnect()) { _ in
            now = Date()
        }
    }

    // MARK: 壁纸

    private var wallpaper: some View {
        ZStack {
            LinearGradient(
                colors: [Color(red: 0.09, green: 0.14, blue: 0.28),
                         Color(red: 0.22, green: 0.30, blue: 0.55),
                         Color(red: 0.45, green: 0.36, blue: 0.62)],
                startPoint: .topLeading, endPoint: .bottomTrailing)
            Circle()
                .fill(Color.white.opacity(0.07))
                .frame(width: 500)
                .blur(radius: 90)
                .offset(x: -160, y: -140)
            Circle()
                .fill(Color.cyan.opacity(0.06))
                .frame(width: 420)
                .blur(radius: 80)
                .offset(x: 200, y: 180)
        }
        .ignoresSafeArea()
    }

    // MARK: 菜单栏

    private var menuBar: some View {
        HStack(spacing: 0) {
            HStack(spacing: 12) {
                HStack(spacing: 6) {
                    Circle().fill(Color(red: 1.0, green: 0.37, blue: 0.34)).frame(width: 11, height: 11)
                    Circle().fill(Color(red: 1.0, green: 0.74, blue: 0.18)).frame(width: 11, height: 11)
                    Circle().fill(Color(red: 0.16, green: 0.80, blue: 0.25)).frame(width: 11, height: 11)
                }
                .padding(.trailing, 4)

                Text("Lumo")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.white)

                ForEach(["文件", "编辑", "查看", "窗口", "帮助"], id: \.self) { t in
                    Text(t)
                        .font(.system(size: 13))
                        .foregroundStyle(.white.opacity(0.9))
                }
            }

            Spacer()

            HStack(spacing: 12) {
                Image(systemName: "wifi")
                    .font(.system(size: 12))
                Image(systemName: "battery.75")
                    .font(.system(size: 12))
                Text(now, format: .dateTime.hour().minute())
                    .font(.system(size: 12.5, weight: .medium))
            }
            .foregroundStyle(.white)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background(.ultraThinMaterial.opacity(0.85))
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color.white.opacity(0.08)).frame(height: 0.5)
        }
    }

    // MARK: 桌面图标

    private var desktopIcons: some View {
        VStack(alignment: .trailing, spacing: 14) {
            ForEach(decorApps, id: \.name) { a in
                Button {
                    decorName = a.name
                    activeWindow = .decor
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: a.icon)
                            .font(.system(size: 18))
                            .foregroundStyle(.white)
                            .frame(width: 40, height: 40)
                            .background(a.color.gradient,
                                        in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                            .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
                        Text(a.name)
                            .font(.system(size: 9))
                            .foregroundStyle(.white.opacity(0.95))
                            .shadow(color: .black.opacity(0.7), radius: 2)
                    }
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: 窗口

    private var windowLayer: some View {
        GeometryReader { geo in
            let w = min(geo.size.width - (showSidebar ? 200 : 90) - 90, 620)
            let h = geo.size.height - 110

            VStack(spacing: 0) {
                HStack(spacing: 7) {
                    Circle().fill(Color(red: 1.0, green: 0.37, blue: 0.34)).frame(width: 11, height: 11)
                    Circle().fill(Color(red: 1.0, green: 0.74, blue: 0.18)).frame(width: 11, height: 11)
                    Circle().fill(Color(red: 0.16, green: 0.80, blue: 0.25)).frame(width: 11, height: 11)

                    Spacer()

                    Text(windowTitle)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.primary)

                    Spacer()

                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Color(white: 0.96))

                Divider()

                content(for: activeWindow)
            }
            .frame(width: max(w, 260), height: max(h, 200))
            .background(Color(.systemBackground))
            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .stroke(Color.black.opacity(0.12), lineWidth: 0.6)
            }
            .shadow(color: .black.opacity(0.38), radius: 22, x: 0, y: 10)
            .position(x: showSidebar ? geo.size.width / 2 + 100 : geo.size.width / 2 - 20,
                      y: geo.size.height / 2 + 4)
        }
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
        case .plugins:  NavigationStack { PluginHubView() }
        case .market:   NavigationStack { DSHMarketView() }
        case .decor:    decorView
        }
    }

    private var decorView: some View {
        VStack(spacing: 12) {
            Spacer()
            Image(systemName: decorApps.first { $0.name == decorName }?.icon ?? "app.fill")
                .font(.system(size: 40))
                .foregroundStyle(.secondary)
            Text(decorName.isEmpty ? "应用" : decorName)
                .font(.system(size: 17, weight: .semibold))
            Text("这是桌面装饰，不是真的应用")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: 侧栏

    private var sidebarOverlay: some View {
        HStack {
            VStack(spacing: 0) {
                HStack {
                    Text("Lumo")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                    Spacer()
                    Button {
                        st.newConversation()
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 12)
                .padding(.top, 34)
                .padding(.bottom, 8)

                Divider().overlay(Color.white.opacity(0.15))

                ScrollView {
                    VStack(alignment: .leading, spacing: 1) {
                        ForEach(st.conversations.prefix(50)) { c in
                            Button {
                                st.switchTo(c.id)
                                activeWindow = .chat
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
                                .padding(.horizontal, 9)
                                .padding(.vertical, 6)
                                .background(
                                    c.id == st.currentID
                                    ? Color.white.opacity(0.18)
                                    : Color.clear,
                                    in: RoundedRectangle(cornerRadius: 6))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 5)
                    .padding(.top, 5)
                }
            }
            .frame(width: 200)
            .background(.ultraThinMaterial)
            .environment(\.colorScheme, .dark)

            Spacer()
        }
        .ignoresSafeArea()
    }

    // MARK: Dock

    private var dock: some View {
        HStack(spacing: 14) {
            dockIcon("对话", "bubble.left.and.bubble.right.fill", .blue, .chat)
            dockIcon("引擎", "cpu.fill", .teal, .engine)
            dockIcon("Python", "chevron.left.forwardslash.chevron.right", .green, .python)
            dockIcon("插件", "puzzlepiece.extension.fill", .purple, .plugins)
            dockIcon("设置", "gearshape.fill", .gray, .settings)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(Color.white.opacity(0.22), lineWidth: 0.5)
        }
        .padding(.bottom, 8)
    }

    private func dockIcon(_ title: String, _ icon: String,
                          _ color: Color, _ kind: AppWindow.Kind) -> some View {
        Button {
            activeWindow = kind
        } label: {
            Image(systemName: icon)
                .font(.system(size: 17))
                .foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .background(color.gradient, in: RoundedRectangle(cornerRadius: 10))
                .overlay(alignment: .bottom) {
                    if activeWindow == kind {
                        Circle().fill(Color.white).frame(width: 4, height: 4)
                            .offset(y: 6)
                    }
                }
        }
        .buttonStyle(.plain)
    }
}

enum AppWindow {
    enum Kind { case chat, engine, settings, python, plugins, market, decor }
}

@MainActor
final class ShellState: ObservableObject {
    static let shared = ShellState()
    @Published var showSettings = false
}
