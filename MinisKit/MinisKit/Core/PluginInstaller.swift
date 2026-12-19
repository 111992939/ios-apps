import Foundation
import zlib

/// 从 npm 下载 DSH 插件并解压到 Documents/dsh/plugins/
@MainActor
enum PluginInstaller {

    static var pluginsDir: URL {
        let d = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("dsh/plugins", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    /// 装一个插件：npm 包名 → 下载 tarball → 解压
    static func install(_ name: String) async -> String {
        guard let ver = await latestVersion(name) else {
            return "找不到这个包（或网络不通）"
        }
        let encoded = name.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? name

        // scoped 包（@scope/name）的 tarball 文件名是 name-ver.tgz（去掉 @scope/）
        let short = name.contains("/") ? String(name.split(separator: "/").last ?? "") : name
        let urlStr = "https://registry.npmjs.org/\(encoded)/-/\(short)-\(ver).tgz"

        guard let u = URL(string: urlStr) else { return "地址无效" }
        var req = URLRequest(url: u)
        req.timeoutInterval = 60

        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200 else {
            return "下载失败"
        }

        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("plug-\(UUID().uuidString).tgz")
        try? data.write(to: tmp)

        let dest = pluginsDir.appendingPathComponent(short, isDirectory: true)
        let ok = unpack(tmp, to: dest)
        try? FileManager.default.removeItem(at: tmp)

        if ok {
            return "已安装 \(short) \(ver) → dsh/plugins/\(short)/"
        }
        return "解压失败"
    }

    /// 取 latest 版本号
    private static func latestVersion(_ name: String) async -> String? {
        let enc = name.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? name
        guard let u = URL(string: "https://registry.npmjs.org/\(enc)/latest") else { return nil }
        var req = URLRequest(url: u)
        req.timeoutInterval = 30
        guard let (d, _) = try? await URLSession.shared.data(for: req),
              let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
              let v = obj["version"] as? String else { return nil }
        return v
    }

    // MARK: 解压（tgz = gzip + tar）

    private static func unpack(_ tgz: URL, to dest: URL) -> Bool {
        guard let tar = gunzip(tgz) else { return false }
        try? FileManager.default.createDirectory(at: dest, withIntermediateDirectories: true)
        untar(tar, to: dest)
        return true
    }

    private static func gunzip(_ src: URL) -> Data? {
        guard let gz = gzopen(src.path, "rb") else { return nil }
        defer { gzclose(gz) }

        var out = Data()
        let chunk = 64 * 1024
        var buf = [UInt8](repeating: 0, count: chunk)

        while true {
            let n = gzread(gz, &buf, UInt32(chunk))
            if n <= 0 { break }
            out.append(contentsOf: buf[0..<Int(n)])
        }
        return out.isEmpty ? nil : out
    }

    private static func untar(_ data: Data, to dir: URL) {
        var offset = 0
        let n = data.count

        while offset + 512 <= n {
            let header = data.subdata(in: offset..<(offset + 512))
            if header.allSatisfy({ $0 == 0 }) { break }

            let name = cString(header, 0, 100)
            let sizeStr = cString(header, 124, 12)
            let size = Int(sizeStr.trimmingCharacters(in: .whitespaces), radix: 8) ?? 0
            offset += 512

            if size > 0 && offset + size <= n {
                let body = data.subdata(in: offset..<(offset + size))
                let clean = name.hasPrefix("./") ? String(name.dropFirst(2)) : name
                let target = dir.appendingPathComponent(clean)
                try? FileManager.default.createDirectory(
                    at: target.deletingLastPathComponent(),
                    withIntermediateDirectories: true)
                try? body.write(to: target)
            }
            offset += ((size + 511) / 512) * 512
        }
    }

    private static func cString(_ d: Data, _ start: Int, _ len: Int) -> String {
        let sub = d.subdata(in: start..<(start + len))
        let bytes = sub.prefix { $0 != 0 }
        return String(bytes: bytes, encoding: .utf8) ?? ""
    }
}
