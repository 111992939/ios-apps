import Foundation

/// 签名结果
struct SignResult {
    /// 可直接安装的 manifest 地址（服务端提供）
    var manifestURL: String?
    /// 签名后的 IPA（本地或远程）
    var ipaData: Data?
    var ipaURL: String?
    var signedBundleID: String?
}

/// 签名后端抽象
protocol SigningBackend {
    func health() async throws -> String
    func sign(ipa: Data, fileName: String,
              bundleID: String?,
              profile: SigningProfile?,
              progress: @escaping (String) -> Void) async throws -> SignResult
}

// MARK: - multipart

struct Multipart {
    let boundary = "----SideloadLite\(UUID().uuidString)"
    private var body = Data()

    var contentType: String { "multipart/form-data; boundary=\(boundary)" }

    mutating func field(_ name: String, _ value: String) {
        body.append(Data("--\(boundary)\r\n".utf8))
        body.append(Data("Content-Disposition: form-data; name=\"\(name)\"\r\n\r\n".utf8))
        body.append(Data("\(value)\r\n".utf8))
    }

    mutating func file(_ name: String, filename: String,
                       mime: String, data: Data) {
        body.append(Data("--\(boundary)\r\n".utf8))
        body.append(Data(
            "Content-Disposition: form-data; name=\"\(name)\"; filename=\"\(filename)\"\r\n"
                .utf8))
        body.append(Data("Content-Type: \(mime)\r\n\r\n".utf8))
        body.append(data)
        body.append(Data("\r\n".utf8))
    }

    mutating func finish() -> Data {
        body.append(Data("--\(boundary)--\r\n".utf8))
        return body
    }
}

// MARK: - 远程签名服务

struct RemoteSigner: SigningBackend {
    let baseURL: String
    let token: String

    private var root: URL? {
        URL(string: baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/")))
    }

    func health() async throws -> String {
        guard let u = root?.appendingPathComponent("health") else {
            throw SideloadError.backend("URL 无效")
        }
        var r = URLRequest(url: u)
        r.timeoutInterval = 8
        if !token.isEmpty { r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        let (d, resp) = try await URLSession.shared.data(for: r)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        let body = String(data: d.prefix(200), encoding: .utf8) ?? ""
        return "HTTP \(code) \(body)"
    }

    func sign(ipa: Data, fileName: String, bundleID: String?,
              profile: SigningProfile?,
              progress: @escaping (String) -> Void) async throws -> SignResult {
        guard let u = root?.appendingPathComponent("sign") else {
            throw SideloadError.backend("URL 无效")
        }

        progress("上传 IPA（\(ipa.count / 1024) KB）…")
        var mp = Multipart()
        if let b = bundleID, !b.isEmpty { mp.field("bundle_id", b) }
        mp.field("filename", fileName)
        mp.file("ipa", filename: fileName,
                mime: "application/octet-stream", data: ipa)
        let body = mp.finish()

        var req = URLRequest(url: u)
        req.httpMethod = "POST"
        req.timeoutInterval = 300
        req.setValue(mp.contentType, forHTTPHeaderField: "Content-Type")
        req.setValue(String(body.count), forHTTPHeaderField: "Content-Length")
        if !token.isEmpty {
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }

        progress("等待签名…")
        let (data, resp) = try await URLSession.shared.upload(for: req, from: body)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else {
            throw SideloadError.backend(
                "HTTP \(code): \(String(data: data.prefix(400), encoding: .utf8) ?? "")")
        }

        // 约定返回 JSON：{manifest_url, ipa_url, bundle_id}
        if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            return SignResult(manifestURL: obj["manifest_url"] as? String,
                              ipaData: nil,
                              ipaURL: obj["ipa_url"] as? String,
                              signedBundleID: obj["bundle_id"] as? String)
        }
        // 否则认为响应体就是签名后的 IPA
        return SignResult(manifestURL: nil, ipaData: data,
                          ipaURL: nil, signedBundleID: bundleID)
    }
}

// MARK: - AltServer（AltStore 兼容）

struct AltServerBackend: SigningBackend {
    let url: String
    let appleID: String

    private var root: URL? {
        var s = url.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if !s.contains("://") { s = "http://" + s }
        return URL(string: s)
    }

    func health() async throws -> String {
        guard let u = root else { throw SideloadError.backend("URL 无效") }
        var r = URLRequest(url: u)
        r.timeoutInterval = 5
        do {
            let (_, resp) = try await URLSession.shared.data(for: r)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            return "AltServer 可达（HTTP \(code)）"
        } catch {
            return "无法连接：\(error.localizedDescription)"
        }
    }

    /// AltServer 的签名端点是 POST /sign，表单字段：file, appleID, password…
    /// 密码不在 App 内保存，由 AltServer 侧缓存或用 App 专用密码。
    func sign(ipa: Data, fileName: String, bundleID: String?,
              profile: SigningProfile?,
              progress: @escaping (String) -> Void) async throws -> SignResult {
        guard let base = root else { throw SideloadError.backend("URL 无效") }
        let u = base.appendingPathComponent("sign")

        progress("发送到 AltServer…")
        var mp = Multipart()
        mp.field("appleID", appleID)
        if let b = bundleID, !b.isEmpty { mp.field("bundleID", b) }
        mp.file("file", filename: fileName,
                mime: "application/octet-stream", data: ipa)

        var req = URLRequest(url: u)
        req.httpMethod = "POST"
        req.timeoutInterval = 300
        req.setValue(mp.contentType, forHTTPHeaderField: "Content-Type")
        let body = mp.finish()

        let (data, resp) = try await URLSession.shared.upload(for: req, from: body)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else {
            throw SideloadError.backend(
                "AltServer 返回 \(code)：\(String(data: data.prefix(300), encoding: .utf8) ?? "")")
        }
        return SignResult(manifestURL: nil, ipaData: data,
                          ipaURL: nil, signedBundleID: bundleID)
    }
}

// MARK: - 设备本地签名（SideStore 路线）

/// SideStore 用 AltSign + anisette 在设备内完成签名，核心是数万行 Apple 私有 API 实现。
/// 本工程不重写该核心，通过 SwiftPM 引入开源实现后由这里调用。
/// 未引入时抛错并给出接入指引。
struct LocalBackend: SigningBackend {
    let anisetteURL: String

    func health() async throws -> String {
        #if canImport(AltSign)
        return "AltSign 已链接，anisette: \(anisetteURL)"
        #else
        return "未链接 AltSign。见 README「设备本地签名」一节。"
        #endif
    }

    func sign(ipa: Data, fileName: String, bundleID: String?,
              profile: SigningProfile?,
              progress: @escaping (String) -> Void) async throws -> SignResult {
        #if canImport(AltSign)
        // 接入点：用 AltSign 的 ZSign/AltSign 完成：
        // 1. anisette 数据（AOSKit）→ Apple ID 登录
        // 2. 申请开发证书 + App ID + 设备注册
        // 3. 用证书签名 IPA（修改 Info.plist 的 CFBundleIdentifier）
        // 4. 返回签名后的 ipaData
        throw SideloadError.backend("AltSign 接入点未实现，请按 README 补齐")
        #else
        throw SideloadError.backend("""
        设备本地签名需要引入开源 AltSign（SideStore 使用）。
        README「设备本地签名」有完整步骤。当前请改用远程签名服务或 AltServer。
        """)
        #endif
    }
}

// MARK: - 工厂

enum BackendFactory {
    static func make(_ cfg: BackendConfig) -> SigningBackend {
        switch cfg.mode {
        case .remoteSigner:
            return RemoteSigner(baseURL: cfg.url, token: cfg.token)
        case .altServer:
            return AltServerBackend(url: cfg.url, appleID: cfg.appleID)
        case .localOnly:
            return LocalBackend(anisetteURL: cfg.anisetteURL)
        }
    }
}
