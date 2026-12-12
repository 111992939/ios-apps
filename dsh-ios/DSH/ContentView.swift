import SwiftUI

@main
struct DSHApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
                .preferredColorScheme(.dark)
        }
    }
}

// MARK: - 主界面（运行时常驻）

struct ContentView: View {
    @ObservedObject private var rt = Runtime.shared
    @State private var showMarket = false

    var body: some View {
        NavigationStack {
            ZStack {
                Color(red: 0.043, green: 0.051, blue: 0.063)
                    .ignoresSafeArea()
                RuntimeWebView()
            }
            .navigationTitle(rt.ready ? "DSH 运行时" : "启动中…")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showMarket = true
                    } label: {
                        Image(systemName: "square.grid.2x2")
                    }
                }
                ToolbarItem(placement: .topBarLeading) {
                    Circle()
                        .fill(rt.ready ? Color.green : Color.orange)
                        .frame(width: 8, height: 8)
                }
            }
            .sheet(isPresented: $showMarket) {
                MarketView()
            }
        }
    }
}

// MARK: - 市场

struct MarketView: View {
    @ObservedObject private var store = PluginStore.shared
    @ObservedObject private var rt = Runtime.shared
    @Environment(\.dismiss) private var dismiss

    @State private var q = ""
    @State private var busyName: String?
    @State private var msg = ""

    private var filtered: [MarketItem] {
        let k = q.trimmingCharacters(in: .whitespaces).lowercased()
        if k.isEmpty { return store.items }
        return store.items.filter {
            $0.name.lowercased().contains(k)
            || $0.title.lowercased().contains(k)
            || $0.desc.lowercased().contains(k)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                if !msg.isEmpty {
                    Section {
                        Text(msg)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }

                if let e = store.error {
                    Section {
                        Text(e).font(.footnote).foregroundStyle(.orange)
                        Button("重试") { Task { await store.refresh() } }
                    }
                }

                Section {
                    ForEach(filtered.prefix(300)) { item in
                        Button {
                            Task { await load(item) }
                        } label: {
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(item.name)
                                        .font(.system(size: 14, weight: .medium))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    if !item.desc.isEmpty {
                                        Text(item.desc)
                                            .font(.system(size: 11))
                                            .foregroundStyle(.secondary)
                                            .lineLimit(2)
                                    }
                                }
                                Spacer(minLength: 4)
                                if busyName == item.name {
                                    ProgressView().scaleEffect(0.7)
                                } else {
                                    Image(systemName: "play.circle")
                                        .foregroundStyle(.tint)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                } header: {
                    HStack {
                        Text("\(filtered.count) 个插件")
                        Spacer()
                        if store.loading { ProgressView().scaleEffect(0.7) }
                    }
                }
            }
            .searchable(text: $q, prompt: "搜插件")
            .navigationTitle("DSH 插件")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
            .task { await store.loadIfNeeded() }
        }
    }

    private func load(_ item: MarketItem) async {
        busyName = item.name
        msg = "正在下载 \(item.name)…"
        defer { busyName = nil }

        guard let code = await store.fetchClient(item.name) else {
            msg = "未找到浏览器端代码（该插件可能只有 Node 部分）"
            return
        }
        let out = await rt.load(id: item.name, code: code)
        rt.note("\(item.name): \(out)")
        msg = out.contains("\"ok\":true") ? "已加载，切到运行时看效果" : out
        if out.contains("\"ok\":true") {
            dismiss()
        }
    }
}
