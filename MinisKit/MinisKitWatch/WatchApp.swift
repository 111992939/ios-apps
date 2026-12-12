import SwiftUI
import Foundation

@main
struct LumoWatchApp: App {
    @StateObject private var link = WatchLink.shared

    var body: some Scene {
        WindowGroup {
            WatchRoot()
                .environmentObject(link)
                .onAppear { link.activate() }
        }
    }
}

// MARK: - 根视图

struct WatchRoot: View {
    @EnvironmentObject var link: WatchLink

    var body: some View {
        NavigationStack {
            TabView {
                AskView()
                HistoryView()
                ModelsView()
            }
            .tabViewStyle(.verticalPage)
        }
    }
}

// MARK: - 状态徽章

struct StatusBadge: View {
    @EnvironmentObject var link: WatchLink
    var compact = false

    private var color: Color {
        if link.reachable { return .green }
        if link.canDirect { return .cyan }
        return .orange
    }

    private var text: String {
        if link.reachable { return "手机已连接" }
        if link.canDirect { return link.active?.name ?? "直连" }
        return "未同步密钥"
    }

    var body: some View {
        HStack(spacing: 4) {
            Circle()
                .fill(color)
                .frame(width: 5, height: 5)
            Text(text)
                .font(.system(size: compact ? 9 : 10, weight: .medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer(minLength: 0)
        }
    }
}

// MARK: - 提问

struct AskView: View {
    @EnvironmentObject var link: WatchLink
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    StatusBadge()

                    // 回答卡片
                    if link.sending {
                        HStack(spacing: 5) {
                            ProgressView().scaleEffect(0.55)
                            Text(link.reachable ? "手机处理中…" : "直连中…")
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 4)
                    } else if !link.reply.isEmpty {
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(spacing: 4) {
                                Image(systemName: "sparkles")
                                    .font(.system(size: 8))
                                Text(link.reachable ? "手机" : (link.active?.name ?? "直连"))
                                    .font(.system(size: 9))
                                Spacer(minLength: 0)
                                Button {
                                    link.reply = ""
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.system(size: 9))
                                        .foregroundStyle(.tertiary)
                                }
                                .buttonStyle(.plain)
                            }
                            .foregroundStyle(.tertiary)

                            Text(link.reply)
                                .font(.system(size: 12))
                                .lineSpacing(1)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.white.opacity(0.07),
                                    in: RoundedRectangle(cornerRadius: 10,
                                                         style: .continuous))
                        .id("reply")
                    }

                    if let e = link.error {
                        HStack(alignment: .top, spacing: 4) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 9))
                            Text(e)
                                .font(.system(size: 10))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .foregroundStyle(.orange)
                        .padding(7)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.orange.opacity(0.12),
                                    in: RoundedRectangle(cornerRadius: 8))
                    }

                    if link.providers.isEmpty && link.reply.isEmpty
                        && link.error == nil && !link.sending {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("还没有同步密钥")
                                .font(.system(size: 10, weight: .medium))
                            Text("手机 Lumo → 设置 → Apple Watch → 同步")
                                .font(.system(size: 9))
                                .foregroundStyle(.tertiary)
                        }
                        .padding(7)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.orange.opacity(0.1),
                                    in: RoundedRectangle(cornerRadius: 8))
                    }

                    // 输入
                    HStack(spacing: 5) {
                        TextField("问点什么", text: $text)
                            .focused($focused)
                            .submitLabel(.send)
                            .onSubmit { send() }
                            .font(.system(size: 13))
                        Button {
                            send()
                        } label: {
                            Image(systemName: "arrow.up.circle.fill")
                                .font(.system(size: 22))
                        }
                        .buttonStyle(.plain)
                        .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty
                                  || link.sending)
                    }
                    .padding(.top, 2)
                    .id("input")
                }
                .padding(.horizontal, 2)
            }
            .onChange(of: link.reply) { _, v in
                if !v.isEmpty {
                    withAnimation { proxy.scrollTo("reply", anchor: .top) }
                }
            }
        }
        .navigationTitle("Lumo")
    }

    private func send() {
        let t = text.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return }
        text = ""
        focused = false
        link.ask(t)
    }
}

// MARK: - 历史

struct HistoryView: View {
    @EnvironmentObject var link: WatchLink

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                if link.history.isEmpty {
                    VStack(spacing: 6) {
                        Image(systemName: "clock")
                            .font(.system(size: 20))
                            .foregroundStyle(.tertiary)
                        Text("还没有对话")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 20)
                }

                ForEach(link.history) { h in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .top, spacing: 3) {
                            Text("Q")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(.tint)
                            Text(h.q)
                                .font(.system(size: 11, weight: .medium))
                                .lineLimit(2)
                            Spacer(minLength: 0)
                        }
                        HStack(alignment: .top, spacing: 3) {
                            Text("A")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(.tertiary)
                            Text(h.a)
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                                .lineLimit(4)
                        }
                        HStack(spacing: 4) {
                            Text(h.via)
                                .font(.system(size: 8))
                            Text("·")
                                .font(.system(size: 8))
                            Text(HistoryView.fmt(h.at))
                                .font(.system(size: 8))
                            Spacer(minLength: 0)
                        }
                        .foregroundStyle(.tertiary)
                    }
                    .padding(7)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.white.opacity(0.055),
                                in: RoundedRectangle(cornerRadius: 9,
                                                     style: .continuous))
                }
            }
            .padding(.horizontal, 2)
        }
        .navigationTitle("历史")
    }

    static func fmt(_ d: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f.string(from: d)
    }
}

// MARK: - 模型

struct ModelsView: View {
    @EnvironmentObject var link: WatchLink
    @State private var confirmClear = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 7) {
                StatusBadge()

                if link.providers.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("还没有同步模型")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        Text("手机 Lumo → 设置 → Apple Watch")
                            .font(.system(size: 9))
                            .foregroundStyle(.tertiary)
                    }
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.orange.opacity(0.1),
                                in: RoundedRectangle(cornerRadius: 8))
                } else {
                    ForEach(link.providers) { p in
                        Button {
                            link.select(p)
                        } label: {
                            HStack(spacing: 6) {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(p.name)
                                        .font(.system(size: 11, weight: .medium))
                                    Text(p.short)
                                        .font(.system(size: 9))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                Spacer(minLength: 2)
                                if link.active?.id == p.id {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.system(size: 12))
                                        .foregroundStyle(.tint)
                                }
                            }
                            .padding(7)
                            .background(
                                link.active?.id == p.id
                                ? Color.accentColor.opacity(0.16)
                                : Color.white.opacity(0.05),
                                in: RoundedRectangle(cornerRadius: 9,
                                                     style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }

                    if let t = link.syncedAt {
                        HStack(spacing: 3) {
                            Image(systemName: "arrow.triangle.2.circlepath")
                                .font(.system(size: 8))
                            Text("同步于 " + ModelsView.fmt(t))
                                .font(.system(size: 9))
                        }
                        .foregroundStyle(.tertiary)
                        .padding(.top, 2)
                    }

                    Button(role: .destructive) {
                        confirmClear = true
                    } label: {
                        Text("清除同步数据")
                            .font(.system(size: 10))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.red.opacity(0.85))
                    .padding(.top, 4)
                }
            }
            .padding(.horizontal, 2)
        }
        .navigationTitle("模型")
        .alert("清除手表上的密钥？", isPresented: $confirmClear) {
            Button("清除", role: .destructive) { link.forgetAll() }
            Button("取消", role: .cancel) {}
        }
    }

    static func fmt(_ d: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm"
        return f.string(from: d)
    }
}
