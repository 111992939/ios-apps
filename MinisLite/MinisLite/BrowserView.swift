import SwiftUI

struct BrowserView: View {
    @State private var address = ""
    @State private var current: URL? = URL(string: "https://www.bing.com")
    @State private var loading = false
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                TextField("输入网址或搜索", text: $address)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .textFieldStyle(.roundedBorder)
                    .focused($focused)
                    .onSubmit { go() }
                Button {
                    go()
                } label: {
                    Image(systemName: "arrow.right.circle.fill").font(.title2)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)

            ZStack {
                if let u = current {
                    WebView(source: .url(u), loading: $loading)
                } else {
                    ContentUnavailableView("输入网址开始", systemImage: "safari")
                }
                if loading {
                    ProgressView().scaleEffect(1.2)
                }
            }
        }
        .navigationTitle("浏览器")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func go() {
        var s = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return }
        if !s.contains("://") {
            if s.contains(".") && !s.contains(" ") {
                s = "https://" + s
            } else {
                let q = s.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
                s = "https://www.bing.com/search?q=" + q
            }
        }
        if let u = URL(string: s) {
            current = u
            focused = false
        }
    }
}
