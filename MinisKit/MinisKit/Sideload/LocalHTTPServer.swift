import Foundation
import Network

/// 极简 HTTP/1.1 服务器，用于 OTA 安装（itms-services 需要能拉取 manifest 和 ipa）。
/// 注意：iOS 对 itms-services 的明文 HTTP 限制较严，部分版本要求 HTTPS。
/// 若安装被拒，请参考 README 配置 TLS（Bundle 内放 server.p12）。
final class LocalHTTPServer {
    static let shared = LocalHTTPServer()

    private var listener: NWListener?
    private var connections: [NWConnection] = []
    private let queue = DispatchQueue(label: "sideload.http")
    private(set) var port: UInt16 = 0

    /// path -> (contentType, body, extraHeaders)
    private var routes: [String: (String, Data)] = [:]

    private init() {}

    // MARK: 路由

    func register(path: String, contentType: String, data: Data) {
        routes[path] = (contentType, data)
    }

    func unregister(path: String) {
        routes.removeValue(forKey: path)
    }

    // MARK: 启停

    @discardableResult
    func start(preferredPort: UInt16 = 0) throws -> UInt16 {
        if listener != nil { return port }

        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true

        let l: NWListener
        if preferredPort > 0, let p = NWEndpoint.Port(rawValue: preferredPort) {
            l = try NWListener(using: params, on: p)
        } else {
            l = try NWListener(using: params)
        }

        l.newConnectionHandler = { [weak self] conn in
            self?.handle(conn)
        }
        l.stateUpdateHandler = { [weak self] state in
            if case .ready = state {
                self?.port = l.port?.rawValue ?? 0
            }
        }
        l.start(queue: queue)
        listener = l

        // 等就绪（最多 2 秒）
        let deadline = Date().addingTimeInterval(2)
        while port == 0 && Date() < deadline {
            usleep(50_000)
        }
        return port
    }

    func stop() {
        listener?.cancel()
        listener = nil
        connections.forEach { $0.cancel() }
        connections.removeAll()
        port = 0
    }

    var baseURL: String { "http://127.0.0.1:\(port)" }

    // MARK: 处理

    private func handle(_ conn: NWConnection) {
        connections.append(conn)
        conn.stateUpdateHandler = { [weak self] state in
            switch state {
            case .failed, .cancelled:
                self?.connections.removeAll { $0 === conn }
            default: break
            }
        }
        conn.start(queue: queue)
        receive(conn, buffer: Data())
    }

    private func receive(_ conn: NWConnection, buffer: Data) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) {
            [weak self] chunk, _, isDone, error in
            guard let self = self else { return }
            if error != nil { conn.cancel(); return }

            var buf = buffer
            if let c = chunk { buf.append(c) }

            // 请求头结束标记
            if let headEnd = buf.range(of: Data("\r\n\r\n".utf8)) {
                let head = String(decoding: buf[..<headEnd.lowerBound], as: UTF8.self)
                self.respond(conn, request: head)
                return
            }
            if isDone { conn.cancel(); return }
            if buf.count > 32 * 1024 { conn.cancel(); return }
            self.receive(conn, buffer: buf)
        }
    }

    private func respond(_ conn: NWConnection, request: String) {
        let firstLine = request.split(separator: "\r\n").first.map(String.init) ?? ""
        let parts = firstLine.split(separator: " ")
        var path = parts.count > 1 ? String(parts[1]) : "/"
        if let q = path.firstIndex(of: "?") { path = String(path[..<q]) }

        var headers = "HTTP/1.1 200 OK\r\n"
        headers += "Connection: close\r\n"
        headers += "Access-Control-Allow-Origin: *\r\n"

        let body: Data
        if let (ct, d) = routes[path] {
            headers += "Content-Type: \(ct)\r\n"
            headers += "Content-Length: \(d.count)\r\n\r\n"
            body = d
        } else {
            let msg = Data("404 Not Found".utf8)
            headers = "HTTP/1.1 404 Not Found\r\nConnection: close\r\n"
                + "Content-Type: text/plain\r\nContent-Length: \(msg.count)\r\n\r\n"
            body = msg
        }

        var out = Data(headers.utf8)
        out.append(body)
        conn.send(content: out, completion: .contentProcessed { _ in
            conn.cancel()
        })
    }
}
