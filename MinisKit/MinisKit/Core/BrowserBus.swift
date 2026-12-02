import SwiftUI
import WebKit

/// 常驻浏览器：模型操作与用户观看是同一个 WebView，实时同步
@MainActor
final class BrowserBus: NSObject, ObservableObject {
    static let shared = BrowserBus()

    let webView: WKWebView
    @Published var isOpen = false
    @Published var pageTitle = "浏览器"
    @Published var urlText = ""
    @Published var loading = false
    @Published var lastAction = ""
    /// 用户手动操作后，把页面内容交给对话
    @Published var handoff: String?

    override init() {
        let cfg = WKWebViewConfiguration()
        cfg.allowsInlineMediaPlayback = true
        cfg.preferences.javaScriptCanOpenWindowsAutomatically = true
        webView = WKWebView(frame: .zero, configuration: cfg)
        super.init()
        webView.navigationDelegate = self
        webView.allowsBackForwardNavigationGestures = true
    }

    // MARK: 打开/关闭

    func open(_ raw: String, title: String? = nil) {
        isOpen = true
        guard let u = Self.normalize(raw) else { return }
        urlText = u.absoluteString
        webView.load(URLRequest(url: u))
    }

    func close() { isOpen = false }

    /// 把当前页面内容交给对话输入框
    func handoffToAI(limit: Int = 3000) async {
        let text = await readText(limit: limit)
        let title = pageTitle
        let url = urlText
        handoff = "【当前页面】\(title)\n\(url)\n\n\(text)"
        isOpen = false
    }

    static func normalize(_ raw: String) -> URL? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        if !s.contains("://") {
            if s.contains(".") && !s.contains(" ") {
                s = "https://" + s
            } else {
                let q = s.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
                s = "https://www.bing.com/search?q=" + q
            }
        }
        return URL(string: s)
    }

    // MARK: 模型可调用的操作

    func navigate(_ raw: String) async -> String {
        guard let u = Self.normalize(raw) else { return "error: url 无效" }
        isOpen = true
        urlText = u.absoluteString
        loading = true
        webView.load(URLRequest(url: u))
        // 等页面基本就绪
        for _ in 0..<12 {
            try? await Task.sleep(nanoseconds: 250_000_000)
            if !loading { break }
        }
        try? await Task.sleep(nanoseconds: 400_000_000)
        let t = webView.title ?? "(无标题)"
        pageTitle = t
        lastAction = "打开 \(u.host ?? "")"
        return "已打开：\(u.absoluteString)\n标题：\(t)"
    }

    func evaluate(_ js: String) async -> String {
        await withCheckedContinuation { c in
            webView.evaluateJavaScript(js) { result, error in
                if let e = error {
                    c.resume(returning: "error: \(e.localizedDescription)")
                } else if let r = result {
                    c.resume(returning: "\(r)")
                } else {
                    c.resume(returning: "(无返回值)")
                }
            }
        }
    }

    /// 取正文（含可见链接）
    func readText(limit: Int = 6000) async -> String {
        let js = """
        (function(){
          var t = document.body ? document.body.innerText : '';
          var links = Array.from(document.querySelectorAll('a[href]'))
              .slice(0, 30)
              .map(function(a){ return '- ' + a.innerText.trim().slice(0,40)
                   + ' → ' + a.getAttribute('href'); })
              .join('\\n');
          return (t || '').slice(0, \(limit)) + '\\n\\n[链接]\\n' + links;
        })()
        """
        let r = await evaluate(js)
        lastAction = "读取正文"
        return r
    }

    func click(_ selector: String) async -> String {
        let js = """
        (function(){
          var sel = \(Self.jsString(selector));
          var el = document.querySelector(sel);
          if (!el) {
            el = Array.from(document.querySelectorAll('a,button,[role=button],input[type=submit]'))
                 .find(function(e){ return (e.innerText||e.value||'').trim().indexOf(sel) >= 0; });
          }
          if (!el) return 'not found: ' + sel;
          el.scrollIntoView({block:'center'});
          el.click();
          return 'clicked: ' + ((el.innerText||el.value||el.tagName) + '').trim().slice(0,40);
        })()
        """
        let r = await evaluate(js)
        try? await Task.sleep(nanoseconds: 900_000_000)
        lastAction = "点击 \(selector)"
        return r
    }

    func typeText(_ selector: String, _ value: String) async -> String {
        let js = """
        (function(){
          var sel = \(Self.jsString(selector));
          var val = \(Self.jsString(value));
          var el = document.querySelector(sel);
          if (!el) return 'not found: ' + sel;
          el.focus();
          el.value = val;
          el.dispatchEvent(new Event('input', {bubbles:true}));
          el.dispatchEvent(new Event('change', {bubbles:true}));
          return 'typed into ' + sel;
        })()
        """
        let r = await evaluate(js)
        lastAction = "输入 \(selector)"
        return r
    }

    func scroll(_ dy: Int) async -> String {
        let r = await evaluate("window.scrollBy(0, \(dy)); String(window.scrollY)")
        lastAction = "滚动 \(dy)"
        return "scrollY = \(r)"
    }

    func goBack() async -> String {
        if webView.canGoBack { webView.goBack(); return "已后退" }
        return "没有上一页"
    }

    func reload() { webView.reload() }

    static func jsString(_ s: String) -> String {
        let d = (try? JSONSerialization.data(withJSONObject: [s])) ?? Data()
        let a = String(data: d, encoding: .utf8) ?? "[\"\"]"
        return String(a.dropFirst().dropLast())
    }
}

// MARK: - 导航代理

extension BrowserBus: WKNavigationDelegate {
    nonisolated func webView(_ webView: WKWebView,
                             didStartProvisionalNavigation navigation: WKNavigation!) {
        Task { @MainActor in
            self.loading = true
            self.urlText = webView.url?.absoluteString ?? self.urlText
        }
    }

    nonisolated func webView(_ webView: WKWebView,
                             didFinish navigation: WKNavigation!) {
        Task { @MainActor in
            self.loading = false
            self.pageTitle = webView.title ?? "网页"
            self.urlText = webView.url?.absoluteString ?? self.urlText
        }
    }

    nonisolated func webView(_ webView: WKWebView,
                             didFail navigation: WKNavigation!, withError error: Error) {
        Task { @MainActor in self.loading = false }
    }

    nonisolated func webView(_ webView: WKWebView,
                             didFailProvisionalNavigation navigation: WKNavigation!,
                             withError error: Error) {
        Task { @MainActor in self.loading = false }
    }
}

// MARK: - 面板

struct BrowserPanel: UIViewRepresentable {
    let webView: WKWebView
    func makeUIView(context: Context) -> WKWebView { webView }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

@MainActor
struct WebSheet: View {
    @ObservedObject private var bus = BrowserBus.shared
    @Environment(\.dismiss) private var dismiss
    @State private var address = ""

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // 地址栏
                HStack(spacing: 6) {
                    Button {
                        Task { _ = await bus.goBack() }
                    } label: {
                        Image(systemName: "chevron.backward")
                    }
                    .disabled(!bus.webView.canGoBack)

                    Button {
                        bus.reload()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }

                    TextField("网址", text: $address)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .keyboardType(.URL)
                        .font(.system(size: 13))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(Color(.secondarySystemBackground),
                                    in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .onSubmit {
                            _ = Task { await bus.navigate(address) }
                        }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)

                if let a = bus.lastAction.nonEmpty {
                    HStack(spacing: 5) {
                        Image(systemName: "hand.tap.fill").font(.system(size: 9))
                        Text(a).font(.system(size: 10))
                        Spacer()
                    }
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 4)
                }

                ZStack(alignment: .top) {
                    BrowserPanel(webView: bus.webView)
                    if bus.loading {
                        ProgressView()
                            .padding(16)
                            .background(.ultraThinMaterial,
                                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .padding(.top, 40)
                    }
                }

                Button {
                    Task { await bus.handoffToAI() }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "wand.and.stars")
                        Text("把这一页交给 AI")
                    }
                    .font(.footnote.weight(.medium))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(.ultraThinMaterial)
                }
                .buttonStyle(.plain)
            }
            .navigationTitle(bus.pageTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") {
                        bus.close()
                        dismiss()
                    }
                }
            }
            .onAppear { address = bus.urlText }
            .onChange(of: bus.urlText) { _, v in
                if !v.isEmpty { address = v }
            }
        }
    }
}

extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}
