import Foundation
import Compression

/// 极简 ZIP 读取器（只读）。支持 stored / deflate，无第三方依赖。
struct ZipEntry {
    let name: String
    let method: UInt16
    let compressedSize: Int
    let uncompressedSize: Int
    let localOffset: Int
}

final class ZipReader {
    private let raw: Data
    private(set) var entries: [ZipEntry] = []
    private var index: [String: ZipEntry] = [:]

    init(data: Data) throws {
        raw = data
        try parse()
    }

    convenience init(url: URL) throws {
        try self.init(data: try Data(contentsOf: url))
    }

    // MARK: 解析

    private func parse() throws {
        guard raw.count > 22 else { throw SideloadError.zip("文件过小") }

        // 从尾部向前找 EOCD (0x06054b50)
        let maxBack = min(raw.count, 65557)
        var eocd = -1
        var i = raw.count - 22
        let lower = raw.count - maxBack
        while i >= lower {
            if u32(i) == 0x06054b50 { eocd = i; break }
            i -= 1
        }
        guard eocd >= 0 else { throw SideloadError.zip("找不到中央目录") }

        let cdOffset = Int(u32(eocd + 16))
        let count = Int(u16(eocd + 10))
        guard cdOffset > 0, cdOffset < raw.count else {
            throw SideloadError.zip("中央目录偏移无效")
        }

        var p = cdOffset
        for _ in 0..<count {
            guard p + 46 <= raw.count, u32(p) == 0x02014b50 else {
                throw SideloadError.zip("中央目录项损坏 @\(p)")
            }
            let method      = u16(p + 10)
            let compSize    = Int(u32(p + 20))
            let uncompSize  = Int(u32(p + 24))
            let nameLen     = Int(u16(p + 28))
            let extraLen    = Int(u16(p + 30))
            let commentLen  = Int(u16(p + 32))
            let localOffset = Int(u32(p + 42))

            guard p + 46 + nameLen <= raw.count else {
                throw SideloadError.zip("文件名越界")
            }
            let name = String(decoding: raw[(p + 46)..<(p + 46 + nameLen)],
                              as: UTF8.self)
            let e = ZipEntry(name: name, method: method,
                             compressedSize: compSize,
                             uncompressedSize: uncompSize,
                             localOffset: localOffset)
            entries.append(e)
            index[name] = e
            p += 46 + nameLen + extraLen + commentLen
        }
    }

    // MARK: 读取

    var fileNames: [String] { entries.map(\.name) }

    func contains(_ path: String) -> Bool { index[path] != nil }

    func data(for path: String) throws -> Data {
        guard let e = index[path] else {
            throw SideloadError.zip("条目不存在: \(path)")
        }
        let lh = e.localOffset
        guard lh + 30 <= raw.count, u32(lh) == 0x04034b50 else {
            throw SideloadError.zip("本地头损坏: \(path)")
        }
        let nameLen  = Int(u16(lh + 26))
        let extraLen = Int(u16(lh + 28))
        let start = lh + 30 + nameLen + extraLen
        let end = start + e.compressedSize
        guard end <= raw.count, start >= 0 else {
            throw SideloadError.zip("数据越界: \(path)")
        }
        let payload = raw.subdata(in: start..<end)

        switch e.method {
        case 0:
            return payload
        case 8:
            return try inflate(payload, expected: e.uncompressedSize, name: path)
        default:
            throw SideloadError.zip("不支持的压缩方式 \(e.method)")
        }
    }

    /// 列出前缀下的所有文件（用于找 Payload/*.app）
    func names(withPrefix p: String) -> [String] {
        fileNames.filter { $0.hasPrefix(p) }
    }

    // MARK: deflate

    private func inflate(_ input: Data, expected: Int, name: String) throws -> Data {
        guard expected > 0 else { return Data() }
        var out = Data(count: expected)
        let written: Int = out.withUnsafeMutableBytes { dst -> Int in
            guard let dstPtr = dst.bindMemory(to: UInt8.self).baseAddress else { return 0 }
            return input.withUnsafeBytes { src -> Int in
                guard let srcPtr = src.bindMemory(to: UInt8.self).baseAddress else { return 0 }
                return compression_decode_buffer(
                    dstPtr, expected, srcPtr, input.count,
                    nil, COMPRESSION_ZLIB)
            }
        }
        guard written > 0 else {
            throw SideloadError.zip("解压失败（可能已加密）: \(name)")
        }
        return out.prefix(written)
    }

    // MARK: 字节读取

    private func u16(_ o: Int) -> UInt16 {
        guard o + 2 <= raw.count else { return 0 }
        return UInt16(raw[o]) | (UInt16(raw[o + 1]) << 8)
    }

    private func u32(_ o: Int) -> UInt32 {
        guard o + 4 <= raw.count else { return 0 }
        return UInt32(raw[o])
            | (UInt32(raw[o + 1]) << 8)
            | (UInt32(raw[o + 2]) << 16)
            | (UInt32(raw[o + 3]) << 24)
    }
}
