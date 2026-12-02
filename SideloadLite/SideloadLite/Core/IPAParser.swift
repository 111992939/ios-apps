import Foundation

/// IPA 解析：提取 Info.plist 关键字段与图标
enum IPAParser {

    static func parse(url: URL) throws -> IPAInfo {
        let zip = try ZipReader(url: url)
        return try parse(zip: zip)
    }

    static func parse(zip: ZipReader) throws -> IPAInfo {
        // 找 Payload/xxx.app/Info.plist
        let candidates = zip.fileNames.filter {
            $0.hasPrefix("Payload/") && $0.hasSuffix(".app/Info.plist")
        }
        guard let plistPath = candidates.first else {
            throw SideloadError.invalidIPA("没有 Payload/*.app/Info.plist")
        }

        let appPrefix = String(plistPath.dropLast("Info.plist".count))
        let data = try zip.data(for: plistPath)
        guard let plist = try? PropertyListSerialization.propertyList(
            from: data, options: [], format: nil) as? [String: Any] else {
            throw SideloadError.invalidIPA("Info.plist 无法解析")
        }

        let bundleID = plist["CFBundleIdentifier"] as? String ?? "unknown"
        let name = (plist["CFBundleDisplayName"] as? String)
            ?? (plist["CFBundleName"] as? String) ?? "未命名"
        let version = plist["CFBundleShortVersionString"] as? String ?? "0"
        let build = plist["CFBundleVersion"] as? String ?? "0"
        let minOS = plist["MinimumOSVersion"] as? String ?? "?"
        let exe = plist["CFBundleExecutable"] as? String ?? ""

        let icon = findIcon(zip: zip, plist: plist, appPrefix: appPrefix)

        return IPAInfo(bundleID: bundleID, name: name, version: version,
                       build: build, minOS: minOS, executable: exe,
                       appPrefix: appPrefix, iconData: icon)
    }

    // MARK: 图标

    private static func findIcon(zip: ZipReader, plist: [String: Any],
                                 appPrefix: String) -> Data? {
        var names: [String] = []

        // CFBundleIcons -> primary -> CFBundleIconFiles
        if let icons = plist["CFBundleIcons"] as? [String: Any],
           let primary = icons["CFBundlePrimaryIcon"] as? [String: Any],
           let files = primary["CFBundleIconFiles"] as? [String] {
            names += files
        }
        // iOS 现代写法：filename 直接给出
        if let icons = plist["CFBundleIcons"] as? [String: Any],
           let primary = icons["CFBundlePrimaryIcon"] as? [String: Any],
           let fn = primary["CFBundleIconName"] as? String {
            names.append(fn)
        }
        names += ["AppIcon60x60@2x", "AppIcon60x60", "Icon"]

        // 在 zip 里找 .app 根目录下的 png，按名字偏好排序
        let pngs = zip.names(withPrefix: appPrefix).filter {
            $0.hasSuffix(".png") && !$0.dropFirst(appPrefix.count).contains("/")
        }

        for want in names {
            if let hit = pngs.first(where: {
                let base = URL(fileURLWithPath: $0).deletingPathExtension()
                    .lastPathComponent
                return base == want || base.hasPrefix(want)
            }), let d = try? zip.data(for: hit) {
                return d
            }
        }
        // 兜底：最大的 png
        var best: (String, Int) = ("", 0)
        for p in pngs {
            if let e = zip.entries.first(where: { $0.name == p }),
               e.uncompressedSize > best.1 {
                best = (p, e.uncompressedSize)
            }
        }
        if !best.0.isEmpty { return try? zip.data(for: best.0) }
        return nil
    }

    // MARK: 重写 Info.plist（改 bundleID / 显示名）

    /// 生成一份修改过 BundleID 的 Info.plist 数据（供签名端使用）
    static func rewritePlist(_ data: Data,
                             bundleID: String?,
                             displayName: String?) throws -> Data {
        guard var plist = try? PropertyListSerialization.propertyList(
            from: data, options: [], format: nil) as? [String: Any] else {
            throw SideloadError.invalidIPA("Info.plist 无法解析")
        }
        if let b = bundleID { plist["CFBundleIdentifier"] = b }
        if let n = displayName { plist["CFBundleDisplayName"] = n }
        return try PropertyListSerialization.data(
            fromPropertyList: plist, format: .binary, options: 0)
    }

    // MARK: 描述文件

    /// 解析 .mobileprovision，返回 (teamID, bundleID, 过期时间, 设备数)
    static func parseProvision(_ data: Data) -> (team: String, appID: String,
                                                 expiry: Date?, devices: Int)? {
        // .mobileprovision 是 CMS 签名包裹的 plist，直接搜 XML 片段
        let marker = "<?xml".data(using: .utf8)!
        guard let start = data.range(of: marker)?.lowerBound else { return nil }
        let tail = data.subdata(in: start..<data.count)
        guard let end = tail.range(of: "</plist>".data(using: .utf8)!)?.upperBound
        else { return nil }
        let xml = tail.subdata(in: 0..<end)

        guard let plist = try? PropertyListSerialization.propertyList(
            from: xml, options: [], format: nil) as? [String: Any] else { return nil }

        let team = (plist["TeamIdentifier"] as? [String])?.first
            ?? (plist["TeamName"] as? String) ?? ""
        let appID = plist["AppIDName"] as? String ?? ""
        let expiry = plist["ExpirationDate"] as? Date
        let devices = (plist["ProvisionedDevices"] as? [String])?.count ?? 0
        return (team, appID, expiry, devices)
    }
}
