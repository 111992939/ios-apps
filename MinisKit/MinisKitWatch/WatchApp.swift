import SwiftUI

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

struct WatchRoot: View {
    @EnvironmentObject var link: WatchLink

    var body: some View {
        NavigationStack {
            TabView {
                AskView()
                HistoryView()
            }
            .tabViewStyle(.verticalPage)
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
            VStack(alignment: .leading, spacing: 8) {
                if link.reachable {
                    HStack(spacing: 4) {
                        Circle().fill(.green).frame(width: 5, height: 5)
                        Text("已连接").font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                } else {
                    HStack(spacing: 4) {
                        Circle().fill(.orange).frame(width: 5, height: 5)
                        Text("手机不在附近").font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                }

                HStack(spacing: 6) {
                    TextField("问点什么", text: $text)
                        .focused($focused)
                        .submitLabel(.send)
                        .onSubmit { send() }
                    Button {
                        send()
                    } label: {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.system(size: 22))
                    }
                    .buttonStyle(.plain)
                    .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)
                }

                if link.sending {
                    HStack(spacing: 5) {
                        ProgressView().scaleEffect(0.6)
                        Text("思考中…").font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                }

                if !link.reply.isEmpty {
                    Text(link.reply)
                        .font(.system(size: 12))
                        .fixedSize(horizontal: false, vertical: true)
                }

                if let e = link.error {
                    Text(e)
                        .font(.system(size: 11))
                        .foregroundStyle(.red)
                }
            }
            .padding(.horizontal, 4)
        }
        .navigationTitle("Lumo")
        .navigationBarTitleDisplayMode(.inline)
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
        List {
            if link.history.isEmpty {
                Text("还没有对话")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            ForEach(link.history) { h in
                VStack(alignment: .leading, spacing: 3) {
                    Text(h.q)
                        .font(.system(size: 11, weight: .medium))
                        .lineLimit(2)
                    Text(h.a)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                }
                .padding(.vertical, 2)
            }
        }
        .navigationTitle("历史")
    }
}
