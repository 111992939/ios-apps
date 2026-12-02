import SwiftUI

@MainActor
struct APIDebugView: View {
    @Environment(\.dismiss) private var dismiss

    @State private var url = "https://httpbin.org/get"
    @State private var method = "GET"
    @State private var headers = ""
    @State private var bodyText = ""
    @State private var respText = ""
    @State private var status = ""
    @State private var elapsed = ""
    @State private var size = ""
    @State private var running = false
    @State private var errorText: String?

    private let methods = ["GET", "POST", "PUT", "PATCH", "DELETE", "HEAD"]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("方法", selection: $method) {
                        ForEach(methods, id: \.self) { Text($0).tag($0) }
                    }
                    .pickerStyle(.segmented)

                    TextField("https://…", text: $url)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .keyboardType(.URL)
                        .font(.system(.body, design: .monospaced))
                } header: {
                    Text("请求")
                }

                Section {
                    TextEditor(text: $headers)
                        .font(.system(.caption, design: .monospaced))
                        .frame(minHeight: 70)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                } header: {
                    Text("Headers")
                } footer: {
                    Text("每行一个，例如：\nAuthorization: Bearer xxx")
                }

                if method != "GET" && method != "HEAD" {
                    Section("Body") {
                        TextEditor(text: $bodyText)
                            .font(.system(.caption, design: .monospaced))
                            .frame(minHeight: 100)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                    }
                }

                Section {
                    Button {
                        Task { await send() }
                    } label: {
                        HStack {
                            Label("发送请求", systemImage: "paperplane.fill")
                            Spacer()
                            if running { ProgressView() }
                        }
                    }
                    .disabled(running)
                }

                if let e = errorText {
                    Section {
                        Text(e).font(.caption).foregroundStyle(.red)
                    }
                }

                if !respText.isEmpty {
                    Section {
                        HStack(spacing: 12) {
                            tag(status, color: statusColor)
                            Text(elapsed).font(.caption2).foregroundStyle(.secondary)
                            Text(size).font(.caption2).foregroundStyle(.secondary)
                            Spacer()
                            Button {
                                UIPasteboard.general.string = respText
                            } label: {
                                Image(systemName: "doc.on.doc").font(.caption)
                            }
                            .buttonStyle(.borderless)
                        }
                        ScrollView {
                            Text(respText)
                                .font(.system(size: 11.5, design: .monospaced))
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .frame(minHeight: 160, maxHeight: 380)
                    } header: {
                        Text("响应")
                    }
                }
            }
            .navigationTitle("API 调试")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            if let f = PreviewKit.formatJSON(respText) {
                                respText = f
                            }
                        } label: { Label("美化响应 JSON", systemImage: "text.alignleft") }
                        Button {
                            if let f = PreviewKit.formatJSON(bodyText) {
                                bodyText = f
                            }
                        } label: { Label("美化请求 Body", systemImage: "curlybraces") }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
        }
    }

    private var statusColor: Color {
        guard let c = Int(status) else { return .red }
        if (200..<300).contains(c) { return .green }
        if (300..<400).contains(c) { return .orange }
        return .red
    }

    private func tag(_ s: String, color: Color) -> some View {
        Text(s)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(color.opacity(0.15), in: Capsule())
            .foregroundStyle(color)
    }

    private func send() async {
        var raw = url.trimmingCharacters(in: .whitespacesAndNewlines)
        if !raw.contains("://"), raw.contains(".") { raw = "https://" + raw }
        guard let u = URL(string: raw) else {
            errorText = "URL 格式不正确"
            return
        }
        running = true
        errorText = nil
        respText = ""
        status = ""
        elapsed = ""
        size = ""

        var req = URLRequest(url: u)
        req.httpMethod = method
        req.timeoutInterval = 45

        for line in headers.components(separatedBy: "\n") {
            let t = line.trimmingCharacters(in: .whitespaces)
            guard !t.isEmpty, let idx = t.firstIndex(of: ":") else { continue }
            let k = String(t[..<idx]).trimmingCharacters(in: .whitespaces)
            let v = String(t[t.index(after: idx)...]).trimmingCharacters(in: .whitespaces)
            if !k.isEmpty { req.setValue(v, forHTTPHeaderField: k) }
        }

        if method != "GET" && method != "HEAD" {
            req.httpBody = Data(bodyText.utf8)
        }

        let t0 = Date()
        do {
            let (d, r) = try await URLSession.shared.data(for: req)
            let ms = Date().timeIntervalSince(t0) * 1000
            elapsed = String(format: "%.0f ms", ms)
            size = d.count > 1024
                ? String(format: "%.1f KB", Double(d.count) / 1024)
                : "\(d.count) B"

            if let h = r as? HTTPURLResponse {
                status = "\(h.statusCode)"
            } else {
                status = "?"
            }

            var text = String(data: d, encoding: .utf8) ?? "(二进制，\(d.count) 字节)"
            if d.count < 60000, let pretty = PreviewKit.formatJSON(text) {
                text = pretty
            }
            respText = String(text.prefix(40000))
            if respText.isEmpty { respText = "(空响应)" }
        } catch {
            status = "err"
            errorText = error.localizedDescription
        }
        running = false
    }
}
