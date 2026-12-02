import SwiftUI

/// 让模型能「打开网页」：工具调用 → 弹出一个内置浏览器面板
@MainActor
final class BrowserBus: ObservableObject {
    static let shared = BrowserBus()

    struct Target: Identifiable, Equatable {
        let id = UUID()
        let url: URL
        let title: String
    }

    @Published var target: Target?

    func open(_ raw: String, title: String? = nil) {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return }
        if !s.contains("://") {
            s = s.contains(".") && !s.contains(" ")
                ? "https://" + s
                : "https://www.bing.com/search?q=" +
                  (s.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "")
        }
        guard let u = URL(string: s) else { return }
        target = Target(url: u, title: title ?? u.host ?? "网页")
    }

    func close() { target = nil }
}

/// 模型/用户共用的网页面板
struct WebSheet: View {
    let target: BrowserBus.Target
    @State private var loading = true
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                WebView(source: .url(target.url), loading: $loading)
                if loading {
                    ProgressView()
                        .padding(18)
                        .background(.ultraThinMaterial,
                                    in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
            }
            .navigationTitle(target.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Text(target.url.host ?? "")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}
