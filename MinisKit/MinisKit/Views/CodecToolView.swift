import SwiftUI
import CryptoKit

@MainActor
struct CodecToolView: View {
    @State private var mode = 0
    @State private var input = ""
    @State private var output = ""
    @State private var stamp = ""
    @State private var stampResult = ""

    private let modes = ["Base64", "URL", "Hex", "JWT", "时间戳"]

    var body: some View {
        List {
            Section {
                Picker("", selection: $mode) {
                    ForEach(0..<modes.count, id: \.self) { i in
                        Text(modes[i]).tag(i)
                    }
                }
                .pickerStyle(.segmented)
                .onChange(of: mode) { _, _ in
                    output = ""
                    stampResult = ""
                }
            }

            if mode == 4 {
                timestampSection
            } else {
                Section("输入") {
                    TextEditor(text: $input)
                        .font(.system(size: 12, design: .monospaced))
                        .frame(minHeight: 90)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                }

                Section("操作") {
                    HStack(spacing: 8) {
                        ForEach(actions, id: \.0) { a in
                            Button(a.0) { run(a.0) }
                                .buttonStyle(.bordered)
                                .font(.footnote)
                        }
                    }
                }

                if !output.isEmpty {
                    Section {
                        Text(output)
                            .font(.system(size: 11.5, design: .monospaced))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Button {
                            UIPasteboard.general.string = output
                        } label: {
                            Label("复制结果", systemImage: "doc.on.doc")
                                .font(.footnote)
                        }
                    } header: {
                        Text("结果")
                    }
                }
            }
        }
        .navigationTitle("编码工具箱")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var actions: [(String, String)] {
        switch mode {
        case 0: return [("编码", ""), ("解码", ""), ("MD5", ""), ("SHA256", "")]
        case 1: return [("URL 编码", ""), ("URL 解码", "")]
        case 2: return [("转 Hex", ""), ("Hex 转回", "")]
        default: return [("解码 JWT", "")]
        }
    }

    private var timestampSection: some View {
        Section {
            TextField("Unix 时间戳（秒）", text: $stamp)
                .keyboardType(.numberPad)
                .font(.system(size: 13, design: .monospaced))
            HStack {
                Button("转日期") { stampToDate() }
                    .buttonStyle(.bordered)
                Button("当前时间") {
                    stamp = String(Int(Date().timeIntervalSince1970))
                    stampToDate()
                }
                .buttonStyle(.bordered)
            }
            if !stampResult.isEmpty {
                Text(stampResult)
                    .font(.system(size: 12, design: .monospaced))
                    .textSelection(.enabled)
            }
        } header: {
            Text("时间戳")
        } footer: {
            Text("当前：\(Int(Date().timeIntervalSince1970))")
        }
    }

    // MARK: 执行

    private func run(_ action: String) {
        let s = input
        switch action {
        case "编码":
            output = Data(s.utf8).base64EncodedString()
        case "解码":
            if let d = Data(base64Encoded: s.trimmingCharacters(in: .whitespacesAndNewlines)) {
                output = String(data: d, encoding: .utf8) ?? "(二进制 \(d.count) 字节)"
            } else {
                output = "不是有效的 Base64"
            }
        case "MD5":
            let h = Insecure.MD5.hash(data: Data(s.utf8))
            output = h.map { String(format: "%02x", $0) }.joined()
        case "SHA256":
            let h = SHA256.hash(data: Data(s.utf8))
            output = h.map { String(format: "%02x", $0) }.joined()
        case "URL 编码":
            output = s.addingPercentEncoding(
                withAllowedCharacters: .alphanumerics) ?? ""
        case "URL 解码":
            output = s.removingPercentEncoding ?? "不是有效的 URL 编码"
        case "转 Hex":
            output = s.utf8.map { String(format: "%02x", $0) }.joined()
        case "Hex 转回":
            let hex = s.replacingOccurrences(of: " ", with: "")
            var bytes = [UInt8]()
            var i = hex.startIndex
            while i < hex.endIndex {
                let j = hex.index(i, offsetBy: 2, limitedBy: hex.endIndex) ?? hex.endIndex
                if let b = UInt8(hex[i..<j], radix: 16) { bytes.append(b) }
                i = j
            }
            output = String(data: Data(bytes), encoding: .utf8)
                ?? "(\(bytes.count) 字节，非文本)"
        case "解码 JWT":
            output = decodeJWT(s)
        default:
            break
        }
    }

    private func decodeJWT(_ raw: String) -> String {
        let parts = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .components(separatedBy: ".")
        guard parts.count >= 2 else { return "不是有效的 JWT（应有 2–3 段）" }

        func b64url(_ s: String) -> String? {
            var t = s.replacingOccurrences(of: "-", with: "+")
                .replacingOccurrences(of: "_", with: "/")
            while t.count % 4 != 0 { t += "=" }
            guard let d = Data(base64Encoded: t) else { return nil }
            return String(data: d, encoding: .utf8)
        }

        func pretty(_ s: String?) -> String {
            guard let s = s else { return "(解码失败)" }
            if let d = s.data(using: .utf8),
               let o = try? JSONSerialization.jsonObject(with: d),
               let p = try? JSONSerialization.data(
                withJSONObject: o,
                options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]) {
                return String(data: p, encoding: .utf8) ?? s
            }
            return s
        }

        var out = "【Header】\n" + pretty(b64url(parts[0]))
        out += "\n\n【Payload】\n" + pretty(b64url(parts[1]))
        if parts.count > 2 {
            out += "\n\n【Signature】\(parts[2].prefix(20))…"
        }
        return out
    }

    private func stampToDate() {
        guard let v = Double(stamp) else {
            stampResult = "请输入数字"
            return
        }
        let d = Date(timeIntervalSince1970: v)
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        f.locale = Locale(identifier: "zh_CN")
        stampResult = "\(f.string(from: d))   (相差 \(relative(d)))"
    }

    private func relative(_ d: Date) -> String {
        let s = Int(d.timeIntervalSinceNow)
        let abs = Swift.abs(s)
        let unit: String
        let n: Int
        if abs < 60 { n = abs; unit = "秒" }
        else if abs < 3600 { n = abs / 60; unit = "分钟" }
        else if abs < 86400 { n = abs / 3600; unit = "小时" }
        else { n = abs / 86400; unit = "天" }
        return s < 0 ? "\(n)\(unit)前" : "\(n)\(unit)后"
    }
}
