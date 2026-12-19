import SwiftUI

/// 通用桌面外壳：Win95 / WinXP / Linux / Material
/// 窗口支持：多开、拖动、改大小、全屏、关闭
@MainActor
struct DesktopShell: View {
    let theme: AppTheme
    @EnvironmentObject private var st: AppState

    private var isXP: Bool { theme == .winxp }
    private var is95: Bool { theme == .win95 }
    private var isLinux: Bool { theme == .linux }

    struct Win: Identifiable {
        let id = UUID()
        var kind: AppWindow.Kind
        var decor: String = ""
        var pos: CGPoint = .zero
        var size: CGSize = CGSize(width: 600, height: 400)
        var full = false
    }

    @State private var wins: [Win] = []
    @State private var dragBase: CGPoint?
    @State private var sizeBase: CGSize?

    private let apps: [(name: String, icon: String, kind: AppWindow.Kind, real: Bool)] = [
        ("Lumo", "bubble.left.and.bubble.right.fill", .chat, true),
        ("设置", "gearshape.fill", .settings, true),
        ("引擎", "cpu.fill", .engine, true),
        ("Python", "chevron.left.forwardslash.chevron.right", .python, true),
        ("插件", "puzzlepiece.extension.fill", .plugins, true),
        ("市场", "shippingbox.fill", .market, true),
        ("终端", "terminal.fill", .decor, false),
        ("访达", "folder.fill", .decor, false),
        ("照片", "photo.fill", .decor, false),
        ("日历", "calendar", .decor, false),
        ("时钟", "clock.fill", .decor, false)
    ]

    var body: some View {
        GeometryReader { geo in
            ZStack {
                background

                VStack(spacing: 0) {
                    topBar
                    grid
                        .padding(.top, 14)
                    Spacer()
                    bottomBar
                }

                ForEach(wins) { w in
                    windowView(w, screen: geo.size)
                }
            }
        }
    }

    // MARK: 打开窗口

    private func openWin(_ k: AppWindow.Kind, decor: String = "") {
        if let i = wins.firstIndex(where: { $0.kind == k && $0.decor == decor }) {
            let w = wins.remove(at: i)
            wins.append(w)      // 移到最前
        } else {
            wins.append(Win(kind: k, decor: decor))
        }
    }

    private func modify(_ id: UUID, _ body: (inout Win) -> Void) {
        guard let i = wins.firstIndex(where: { $0.id == id }) else { return }
        body(&wins[i])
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
                    withAnimation(.easeInOut(duration: 0.15)) {
                        if a.real { openWin(a.kind) }
                        else { openWin(.decor, decor: a.name) }
                    }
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

    // MARK: 底部 Dock

    private var bottomBar: some View {
        HStack(spacing: 10) {
            ForEach([AppWindow.Kind.chat, .engine, .python, .settings], id: \.self) { k in
                Button {
                    withAnimation(.easeInOut(duration: 0.15)) { openWin(k) }
                } label: {
                    Image(systemName: iconFor(k))
                        .font(.system(size: 16))
                        .foregroundStyle(wins.contains { $0.kind == k }
                                         ? Color(red: 1.0, green: 0.62, blue: 0.20)
                                         : .white.opacity(0.7))
                        .frame(width: 40, height: 34)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 4)
        .background(Color.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 14))
        .padding(.bottom, 26)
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

    private func windowView(_ w: Win, screen: CGSize) -> some View {
        let width = w.full ? screen.width : w.size.width
        let height = w.full ? screen.height : w.size.height
        let cx = w.full ? screen.width / 2 : screen.width / 2 + w.pos.x
        let cy = w.full ? screen.height / 2 : screen.height / 2 + w.pos.y

        return VStack(spacing: 0) {
            // 标题栏
            HStack(spacing: 6) {
                // 关闭
                Button {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        wins.removeAll { $0.id == w.id }
                    }
                } label: {
                    Text("×")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(isLinux ? .red : (is95 || isXP ? .black : .white))
                        .frame(width: 20, height: 18)
                        .background(closeBG)
                }
                .buttonStyle(.plain)

                // 全屏
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        modify(w.id) { $0.full.toggle() }
                    }
                } label: {
                    Text(w.full ? "❐" : "⤢")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(isLinux ? .gray : (is95 || isXP ? .black : .white))
                        .frame(width: 20, height: 18)
                        .background(closeBG)
                }
                .buttonStyle(.plain)

                Spacer(minLength: 0)

                Text(titleOf(w))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(isLinux ? .white : (is95 || isXP ? .white : .primary))
                    .lineLimit(1)

                Spacer(minLength: 0)
                Color.clear.frame(width: 46, height: 18)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(titleBG)
            .contentShape(Rectangle())
            .gesture(
                DragGesture()
                    .onChanged { v in
                        if dragBase == nil { dragBase = w.pos }
                        let base = dragBase ?? .zero
                        modify(w.id) {
                            $0.pos = CGPoint(x: base.x + v.translation.width,
                                             y: base.y + v.translation.height)
                        }
                    }
                    .onEnded { _ in dragBase = nil }
            )

            content(w)
        }
        .frame(width: width, height: height)
        .background(isLinux ? Color(red: 0.05, green: 0.055, blue: 0.06) : Color(.systemBackground))
        .clipShape(RoundedRectangle(cornerRadius: is95 ? 0 : isXP ? 8 : 12, style: .continuous))
        .overlay(alignment: .bottomTrailing) {
            if !w.full {
                // 右下角拉柄
                Image(systemName: "line.diagonal")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture()
                            .onChanged { v in
                                if sizeBase == nil { sizeBase = w.size }
                                let base = sizeBase ?? w.size
                                modify(w.id) {
                                    $0.size = CGSize(
                                        width: max(280, base.width + v.translation.width),
                                        height: max(200, base.height + v.translation.height))
                                }
                            }
                            .onEnded { _ in sizeBase = nil }
                    )
            }
        }
        .shadow(color: .black.opacity(0.45), radius: 20, y: 8)
        .position(x: cx, y: cy)
        .zIndex(zIndex(w))
    }

    private func zIndex(_ w: Win) -> Double {
        Double(wins.firstIndex(where: { $0.id == w.id }) ?? 0)
    }

    private var titleBG: AnyShapeStyle {
        if isLinux { return AnyShapeStyle(Color(red: 0.09, green: 0.10, blue: 0.11)) }
        if isXP {
            return AnyShapeStyle(LinearGradient(colors: [Color(red: 0.12, green: 0.35, blue: 0.85),
                                                          Color(red: 0.35, green: 0.60, blue: 0.98)],
                                                startPoint: .leading, endPoint: .trailing))
        }
        if is95 { return AnyShapeStyle(Color(red: 0.0, green: 0.0, blue: 0.5)) }
        return AnyShapeStyle(Color(white: 0.94))
    }

    private var closeBG: AnyShapeStyle {
        if isLinux { return AnyShapeStyle(Color.white.opacity(0.08)) }
        if is95 || isXP { return AnyShapeStyle(Color(white: 0.78)) }
        return AnyShapeStyle(Color.white.opacity(0.18))
    }

    private func titleOf(_ w: Win) -> String {
        switch w.kind {
        case .chat: return st.conversations.first { $0.id == st.currentID }?.title ?? "对话"
        case .engine: return "本机引擎"
        case .settings: return "设置"
        case .python: return "Python"
        case .plugins: return "插件"
        case .market: return "DSH 市场"
        case .decor: return w.decor.isEmpty ? "应用" : w.decor
        }
    }

    @ViewBuilder
    private func content(_ w: Win) -> some View {
        if isLinux {
            Group {
                switch w.kind {
                case .chat: NavigationStack { ChatView() }
                case .engine: NavigationStack { EngineView() }
                case .python: NavigationStack { PythonREPLView() }
                case .settings: NavigationStack { SettingsHubView() }
                case .plugins: NavigationStack { PluginHubView() }
                case .market: NavigationStack { DSHMarketView() }
                case .decor: DecorAppHost(name: w.decor)
                }
            }
            .preferredColorScheme(.dark)
        } else {
            switch w.kind {
            case .chat: NavigationStack { ChatView() }
            case .engine: NavigationStack { EngineView() }
            case .python: NavigationStack { PythonREPLView() }
            case .settings: NavigationStack { SettingsHubView() }
            case .plugins: NavigationStack { PluginHubView() }
            case .market: NavigationStack { DSHMarketView() }
            case .decor: DecorAppHost(name: w.decor)
            }
        }
    }
}
