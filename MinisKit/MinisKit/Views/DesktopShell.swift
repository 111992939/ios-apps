import SwiftUI

/// 通用桌面外壳：Win95 / WinXP / Linux / Material 用
@MainActor
struct DesktopShell: View {
    let theme: AppTheme
    @EnvironmentObject private var st: AppState
    @State private var open: AppWindow.Kind?
    @State private var decorName = ""

    private var isXP: Bool { theme == .winxp }
    private var is95: Bool { theme == .win95 }
    private var isLinux: Bool { theme == .linux }

    private let apps: [(name: String, icon: String, kind: AppWindow.Kind, real: Bool)] = [
        ("Lumo", "bubble.left.and.bubble.right.fill", .chat, true),
        ("设置", "gearshape.fill", .settings, true),
        ("引擎", "cpu.fill", .engine, true),
        ("Python", "chevron.left.forwardslash.chevron.right", .python, true),
        ("插件", "puzzlepiece.extension.fill", .plugins, true),
        ("市场", "shippingbox.fill", .market, true),
        ("访达", "folder.fill", .decor, false),
        ("照片", "photo.fill", .decor, false),
        ("日历", "calendar", .decor, false),
        ("时钟", "clock.fill", .decor, false)
    ]

    var body: some View {
        ZStack {
            background

            VStack(spacing: 0) {
                topBar
                grid
                    .padding(.top, 14)
                Spacer()
                bottomBar
            }

            if let k = open {
                window(k)
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }
        }
        .ignoresSafeArea(.keyboard, edges: .bottom)
    }

    // MARK: 背景

    private var background: some View {
        Group {
            if isLinux {
                Color(red: 0.03, green: 0.035, blue: 0.04)
            } else if isXP {
                LinearGradient(colors: [Color(red: 0.16, green: 0.35, blue: 0.72),
                                        Color(red: 0.45, green: 0.62, blue: 0.88)],
                               startPoint: .top, endPoint: .bottom)
            } else if is95 {
                Color(red: 0.0, green: 0.35, blue: 0.45)
            } else {
                LinearGradient(colors: [Color(red: 0.13, green: 0.14, blue: 0.22),
                                        Color(red: 0.30, green: 0.22, blue: 0.42)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
            }
        }
        .ignoresSafeArea()
    }

    // MARK: 顶栏

    private var topBar: some View {
        HStack(spacing: 10) {
            if is95 || isXP {
                HStack(spacing: 4) {
                    Image(systemName: "square.grid.2x2.fill").font(.system(size: 10))
                    Text("开始").font(.system(size: 12, weight: .bold))
                }
                .foregroundStyle(isXP ? .white : .black)
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(
                    isXP
                    ? AnyShapeStyle(LinearGradient(colors: [Color(red: 0.45, green: 0.80, blue: 0.35),
                                                             Color(red: 0.25, green: 0.65, blue: 0.20)],
                                                   startPoint: .top, endPoint: .bottom))
                    : AnyShapeStyle(Color(white: 0.78)),
                    in: RoundedRectangle(cornerRadius: isXP ? 5 : 0))
                Spacer()
                Text(Date(), style: .time)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(.white)
            } else if isLinux {
                Text("lumo@iphone").foregroundStyle(Color(red: 0.35, green: 0.90, blue: 0.45))
                Text(":").foregroundStyle(Color(red: 0.75, green: 0.95, blue: 0.75))
                Text("~").foregroundStyle(Color(red: 0.4, green: 0.6, blue: 0.95))
                Spacer()
                Text(Date(), style: .time).foregroundStyle(.gray)
            } else {
                Text("Lumo").font(.system(size: 13, weight: .bold)).foregroundStyle(.white)
                Spacer()
                Text(Date(), style: .time)
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.8))
            }
        }
        .font(.system(size: 11, design: .monospaced))
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(
            isLinux ? AnyShapeStyle(Color(red: 0.09, green: 0.10, blue: 0.11))
            : isXP ? AnyShapeStyle(LinearGradient(colors: [Color(red: 0.16, green: 0.40, blue: 0.85),
                                                             Color(red: 0.08, green: 0.25, blue: 0.65)],
                                                   startPoint: .top, endPoint: .bottom))
            : AnyShapeStyle(Color(white: 0.78))
        )
    }

    // MARK: 图标网格

    private var grid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: 4),
                  spacing: 16) {
            ForEach(apps, id: \.name) { a in
                Button {
                    if a.real { withAnimation { open = a.kind } }
                    else { decorName = a.name; withAnimation { open = .decor } }
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: a.icon)
                            .font(.system(size: 20))
                            .foregroundStyle(.white)
                            .frame(width: 46, height: 46)
                            .background(iconBG(a), in: RoundedRectangle(cornerRadius: 10))
                            .overlay {
                                RoundedRectangle(cornerRadius: 10)
                                    .stroke(Color.white.opacity(0.35), lineWidth: 0.5)
                            }
                        Text(a.name)
                            .font(.system(size: 9))
                            .foregroundStyle(.white)
                            .shadow(color: .black.opacity(0.6), radius: 2)
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
    }

    private func iconBG(_ a: (name: String, icon: String, kind: AppWindow.Kind, real: Bool)) -> LinearGradient {
        if !a.real { return LinearGradient(colors: [.gray, .gray.opacity(0.6)],
                                           startPoint: .top, endPoint: .bottom) }
        switch a.kind {
        case .chat:     return LinearGradient(colors: [.purple, .indigo], startPoint: .top, endPoint: .bottom)
        case .settings: return LinearGradient(colors: [.gray, .gray.opacity(0.7)], startPoint: .top, endPoint: .bottom)
        case .engine:   return LinearGradient(colors: [.teal, .cyan], startPoint: .top, endPoint: .bottom)
        case .python:   return LinearGradient(colors: [.green, .teal], startPoint: .top, endPoint: .bottom)
        case .plugins:  return LinearGradient(colors: [.purple, .pink], startPoint: .top, endPoint: .bottom)
        case .market:   return LinearGradient(colors: [.orange, .yellow], startPoint: .top, endPoint: .bottom)
        default:        return LinearGradient(colors: [.blue, .cyan], startPoint: .top, endPoint: .bottom)
        }
    }

    // MARK: 底部

    private var bottomBar: some View {
        HStack(spacing: 10) {
            ForEach([AppWindow.Kind.chat, .engine, .python, .settings], id: \.self) { k in
                Button {
                    withAnimation { open = k }
                } label: {
                    Image(systemName: iconFor(k))
                        .font(.system(size: 16))
                        .foregroundStyle(open == k ? Color(red: 1.0, green: 0.62, blue: 0.20) : .white.opacity(0.7))
                        .frame(width: 40, height: 34)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 4)
        .background(Color.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 14))
        .padding(.bottom, 8)
    }

    private func iconFor(_ k: AppWindow.Kind) -> String {
        switch k {
        case .chat: return "bubble.left.and.bubble.right.fill"
        case .engine: return "cpu.fill"
        case .python: return "chevron.left.forwardslash.chevron.right"
        case .settings: return "gearshape.fill"
        default: return "square.grid.2x2"
        }
    }

    // MARK: 窗口

    @ViewBuilder
    private func window(_ k: AppWindow.Kind) -> some View {
        GeometryReader { geo in
            VStack(spacing: 0) {
                HStack(spacing: 6) {
                    if is95 || isXP {
                        Text("×")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.black)
                            .frame(width: 18, height: 16)
                            .background(Color(white: 0.78))
                            .overlay(Rectangle().stroke(Color.gray, lineWidth: 0.5))
                            .onTapGesture { withAnimation { open = nil } }
                    } else if isLinux {
                        Text("×")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.red)
                            .onTapGesture { withAnimation { open = nil } }
                    } else {
                        Circle().fill(Color.red.opacity(0.9)).frame(width: 11, height: 11)
                            .onTapGesture { withAnimation { open = nil } }
                    }

                    Spacer()

                    Text(titleOf(k))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(isLinux ? .white : .primary)

                    Spacer()

                    if is95 || isXP {
                        Text("□").font(.system(size: 10)).foregroundStyle(.black.opacity(0.5))
                            .frame(width: 18)
                    } else {
                        Image(systemName: "arrow.clockwise").font(.system(size: 10)).foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(
                    isLinux ? AnyShapeStyle(Color(red: 0.09, green: 0.10, blue: 0.11))
                    : isXP ? AnyShapeStyle(LinearGradient(colors: [Color(red: 0.12, green: 0.35, blue: 0.85),
                                                                     Color(red: 0.35, green: 0.60, blue: 0.98)],
                                                           startPoint: .leading, endPoint: .trailing))
                    : is95 ? AnyShapeStyle(Color(red: 0.0, green: 0.0, blue: 0.5))
                    : AnyShapeStyle(Color(white: 0.94))
                )

                content(k)
            }
            .frame(width: min(geo.size.width - 24, 640), height: geo.size.height - 110)
            .background(isLinux ? Color(red: 0.05, green: 0.055, blue: 0.06) : Color(.systemBackground))
            .clipShape(RoundedRectangle(cornerRadius: is95 ? 0 : isXP ? 8 : 12, style: .continuous))
            .shadow(color: .black.opacity(0.45), radius: 20, y: 8)
            .position(x: geo.size.width / 2, y: geo.size.height / 2 + 8)
        }
        .background(Color.black.opacity(0.35).ignoresSafeArea())
    }

    private func titleOf(_ k: AppWindow.Kind) -> String {
        switch k {
        case .chat: return st.conversations.first { $0.id == st.currentID }?.title ?? "对话"
        case .engine: return "本机引擎"
        case .settings: return "设置"
        case .python: return "Python"
        case .plugins: return "插件"
        case .market: return "DSH 市场"
        case .decor: return decorName.isEmpty ? "应用" : decorName
        }
    }

    @ViewBuilder
    private func content(_ k: AppWindow.Kind) -> some View {
        if isLinux {
            Group {
                switch k {
                case .chat: NavigationStack { ChatView() }
                case .engine: NavigationStack { EngineView() }
                case .python: NavigationStack { PythonREPLView() }
                case .settings: NavigationStack { SettingsHubView() }
                case .plugins: NavigationStack { PluginHubView() }
                case .market: NavigationStack { DSHMarketView() }
                case .decor: decorView
                }
            }
            .preferredColorScheme(.dark)
        } else {
            switch k {
            case .chat: NavigationStack { ChatView() }
            case .engine: NavigationStack { EngineView() }
            case .python: NavigationStack { PythonREPLView() }
            case .settings: NavigationStack { SettingsHubView() }
            case .plugins: NavigationStack { PluginHubView() }
            case .market: NavigationStack { DSHMarketView() }
            case .decor: decorView
            }
        }
    }

    private var decorView: some View {
        VStack(spacing: 10) {
            Spacer()
            Image(systemName: "app.fill").font(.system(size: 36)).foregroundStyle(.secondary)
            Text(decorName).font(.system(size: 16, weight: .semibold))
            Text("这是桌面装饰，不是真的应用").font(.footnote).foregroundStyle(.secondary)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
