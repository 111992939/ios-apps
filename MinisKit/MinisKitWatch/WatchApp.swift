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

    private var color: Color {
        if link.reachable { return .green }
        if link.canDirect { return .cyan }
        return .orange
    }

    private var text: String {
        if link.reachable { return "手机已连接" }
        if link.canDirect { return "直连 · \(link.active?.name ?? "")" }
        return "未同步密钥"
    }

    var body: some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 5, height: 5)
            Text(text)
                .font(.system(size: 10))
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
        ScrollView {
            VStack(alignment: .leading, spacing: 7) {
                StatusBadge()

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
                            .font(.system(size: 21))
                    }
                    .buttonStyle(.plain)
                    .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty || link.sending)
                }

                if link.sending {
                    HStack(spacing: 5) {
                        ProgressView().scaleEffect(0.6)
                        Text(link.reachable ? "手机处理中…" : "直连中…")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                }

                if !link.reply.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(link.reply)
                            .font(.system(size: 12))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(7)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.gray.opacity(0.18), in: RoundedRectangle(cornerRadius: 8))
                }

                if let e = link.error {
                    Text(e)
                        .font(.system(size: 10))
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if link.providers.isEmpty && link.reply.isEmpty && link.error == nil {
                    Text("在手机 Lumo → 设置 → Apple Watch → 同步密钥，手表就能单独用了")
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.horizontal, 3)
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
            VStack(alignment: .leading, spacing: 8) {
                if link.history.isEmpty {
                    Text("还没有对话")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                ForEach(link.history) { h in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 4) {
                            Text(h.q)
                                .font(.system(size: 11, weight: .semibold))
                                .lineLimit(2)
                            Spacer(minLength: 2)
                            Text(h.via)
                                .font(.system(size: 8))
                                .foregroundStyle(.tertiary)
                        }
                        Text(h.a)
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                            .lineLimit(4)
                    }
                    .padding(6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.gray.opacity(0.14), in: RoundedRectangle(cornerRadius: 7))
                }
            }
            .padding(.horizontal, 3)
        }
        .navigationTitle("历史")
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
                    Text("还没有同步模型")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Text("手机端 → 设置 → Apple Watch → 同步密钥到手表")
                        .font(.system(size: 9))
                        .foregroundStyle(.tertiary)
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
                                        .font(.system(size: 11))
                                        .foregroundStyle(.tint)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                        .buttonStyle(.plain)
                    }

                    if let t = link.syncedAt {
                        Text("同步于 " + Self.fmt(t))
                            .font(.system(size: 9))
                            .foregroundStyle(.tertiary)
                            .padding(.top, 2)
                    }

                    Button(role: .destructive) {
                        confirmClear = true
                    } label: {
                        Text("清除同步数据")
                            .font(.system(size: 10))
                    }
                }
            }
            .padding(.horizontal, 3)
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
