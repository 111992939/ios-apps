import SwiftUI

@MainActor
struct RegexToolView: View {
    @State private var pattern = ""
    @State private var sample = ""
    @State private var ignoreCase = true
    @State private var multiline = true
    @State private var error: String?
    @State private var matches: [NSTextCheckingResult] = []
    @State private var highlighted = AttributedString()

    private let presets: [(String, String)] = [
        ("邮箱", #"[\w.+-]+@[\w-]+\.[\w.]+"#),
        ("URL", #"https?://[^\s]+"#),
        ("手机号", #"1[3-9]\d{9}"#),
        ("IPv4", #"\b(\d{1,3}\.){3}\d{1,3}\b"#),
        ("日期", #"\d{4}-\d{2}-\d{2}"#),
        ("十六进制色", #"#([0-9a-fA-F]{3}|[0-9a-fA-F]{6})\b"#)
    ]

    var body: some View {
        List {
            Section("正则") {
                TextField("输入正则表达式", text: $pattern, axis: .vertical)
                    .font(.system(size: 12.5, design: .monospaced))
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .onChange(of: pattern) { _, _ in evaluate() }

                HStack(spacing: 14) {
                    Toggle("忽略大小写", isOn: $ignoreCase)
                        .font(.caption)
                        .onChange(of: ignoreCase) { _, _ in evaluate() }
                    Toggle("多行", isOn: $multiline)
                        .font(.caption)
                        .onChange(of: multiline) { _, _ in evaluate() }
                }
            }

            Section("常用") {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        ForEach(presets, id: \.0) { p in
                            Button(p.0) {
                                pattern = p.1
                                evaluate()
                            }
                            .font(.caption)
                            .buttonStyle(.bordered)
                            .buttonBorderShape(.capsule)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }

            Section("测试文本") {
                TextEditor(text: $sample)
                    .font(.system(size: 12, design: .monospaced))
                    .frame(minHeight: 110)
                    .autocorrectionDisabled()
                    .onChange(of: sample) { _, _ in evaluate() }
            }

            if let e = error {
                Section {
                    Text(e).font(.caption).foregroundStyle(.red)
                }
            } else if !pattern.isEmpty {
                Section {
                    if sample.isEmpty {
                        Text("在上面输入测试文本").font(.caption).foregroundStyle(.secondary)
                    } else {
                        Text(highlighted)
                            .font(.system(size: 13, design: .monospaced))
                            .textSelection(.enabled)
                    }
                } header: {
                    Text("高亮（\(matches.count) 处匹配）")
                }
            }

            if !matches.isEmpty {
                Section("匹配详情") {
                    ForEach(Array(matches.prefix(20).enumerated()), id: \.offset) { i, m in
                        VStack(alignment: .leading, spacing: 3) {
                            Text("#\(i + 1)  \((sample as NSString).substring(with: m.range))")
                                .font(.system(size: 11.5, design: .monospaced))
                            if m.numberOfRanges > 1 {
                                ForEach(1..<m.numberOfRanges, id: \.self) { g in
                                    let r = m.range(at: g)
                                    if r.location != NSNotFound {
                                        Text("  组\(g): \((sample as NSString).substring(with: r))")
                                            .font(.system(size: 10.5, design: .monospaced))
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("正则测试")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { evaluate() }
    }

    private func evaluate() {
        error = nil
        matches = []
        highlighted = AttributedString(sample)

        guard !pattern.isEmpty else { return }

        var opts: NSRegularExpression.Options = []
        if ignoreCase { opts.insert(.caseInsensitive) }
        if multiline { opts.insert(.anchorsMatchLines) }

        do {
            let re = try NSRegularExpression(pattern: pattern, options: opts)
            let ns = sample as NSString
            let all = re.matches(in: sample, range: NSRange(location: 0, length: ns.length))
            matches = all

            let attr = NSMutableAttributedString(string: sample)
            let base = UIColor.secondaryLabel
            attr.addAttribute(.foregroundColor, value: base,
                              range: NSRange(location: 0, length: ns.length))
            for m in all {
                attr.addAttribute(.backgroundColor,
                                  value: UIColor.systemYellow.withAlphaComponent(0.35),
                                  range: m.range)
                attr.addAttribute(.foregroundColor, value: UIColor.label, range: m.range)
            }
            highlighted = AttributedString(attr)
        } catch {
            self.error = error.localizedDescription
        }
    }
}
