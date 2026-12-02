import Foundation
import UIKit

/// 负责生成 OTA 清单并触发系统安装
enum Installer {

    // MARK: 生成 manifest.plist

    static func manifest(bundleID: String,
                         version: String,
                         title: String,
                         ipaURL: String,
                         iconURL: String? = nil) -> Data {
        var iconAsset = ""
        if let i = iconURL {
            iconAsset = """
                    <dict>
                        <key>kind</key><string>display-image</string>
                        <key>needs-shine</key><false/>
                        <key>url</key><string>\(i)</string>
                    </dict>
            """
        }

        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" \
        "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
            <key>items</key>
            <array>
                <dict>
                    <key>assets</key>
                    <array>
                        <dict>
                            <key>kind</key><string>software-package</string>
                            <key>url</key><string>\(ipaURL)</string>
                        </dict>
        \(iconAsset)
                    </array>
                    <key>metadata</key>
                    <dict>
                        <key>bundle-identifier</key><string>\(bundleID)</string>
                        <key>bundle-version</key><string>\(version)</string>
                        <key>kind</key><string>software</string>
                        <key>title</key><string>\(xmlEscape(title))</string>
                    </dict>
                </dict>
            </array>
        </dict>
        </plist>
        """
        return Data(xml.utf8)
    }

    private static func xmlEscape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    // MARK: 本地 OTA 安装

    /// 用本机 HTTP 服务安装。返回用于记录的 info。
    @MainActor
    static func installLocal(ipaURL: URL, info: IPAInfo,
                             iconData: Data?) async throws {
        let server = LocalHTTPServer.shared
        let port = try server.start(preferredPort: 8090)
        guard port > 0 else { throw SideloadError.install("本地服务启动失败") }

        // 读取 ipa 并注册
        let data = try Data(contentsOf: ipaURL)
        server.register(path: "/app.ipa",
                        contentType: "application/octet-stream", data: data)

        var iconURL: String? = nil
        if let ic = iconData {
            server.register(path: "/icon.png", contentType: "image/png", data: ic)
            iconURL = "\(server.baseURL)/icon.png"
        }

        let m = manifest(bundleID: info.bundleID,
                         version: info.version,
                         title: info.name,
                         ipaURL: "\(server.baseURL)/app.ipa",
                         iconURL: iconURL)
        server.register(path: "/manifest.plist",
                        contentType: "text/xml", data: m)

        let manifestURL = "\(server.baseURL)/manifest.plist"
        guard let encoded = manifestURL.addingPercentEncoding(
            withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string:
                "itms-services://?action=download-manifest&url=\(encoded)") else {
            throw SideloadError.install("清单 URL 无效")
        }

        let ok = await UIApplication.shared.open(url)
        if !ok {
            throw SideloadError.install(
                "系统拒绝打开安装链接。iOS 通常要求 HTTPS，请配置 TLS 或改用签名服务直连安装。")
        }
    }

    // MARK: 远程安装（服务端返回 itms-services）

    @MainActor
    static func installRemote(manifestURL: String) async throws {
        guard let encoded = manifestURL.addingPercentEncoding(
            withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string:
                "itms-services://?action=download-manifest&url=\(encoded)") else {
            throw SideloadError.install("清单 URL 无效")
        }
        let ok = await UIApplication.shared.open(url)
        if !ok { throw SideloadError.install("无法打开安装链接") }
    }
}
