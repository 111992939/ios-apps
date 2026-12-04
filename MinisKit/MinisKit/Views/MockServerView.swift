import SwiftUI
import Darwin

struct MockRoute: Identifiable, Codable, Equatable {
    var id = UUID()
    var path = "/api/hello"
    var body = "{\n  \"ok\": true\n}"

    var contentType: String {
        body.trimmingCharacters(in: .whitespaces).hasPrefix("{")
            ? "application/json" : "text/plain; charset=utf-8"
    }
}

@MainActor
final class MockServer: ObservableObject {
    static let shared = MockServer()

    @Published var routes: [MockRoute] = []
    @Published var running = false
    @Published var port: UInt16 = 0

    private let key = "mock.routes.v1"

    init() { load() }

    func load() {
        if let d = UserDefaults.standard.data(forKey: key),
           let v = try? JSONDecoder().decode([MockRoute].self, from: d),
           !v.isEmpty {
            routes = v
        } else {
            routes = [MockRoute()]
        }
    }

    func save() {
        if let d = try? JSONEncoder().encode(routes) {
            UserDefaults.standard.set(d, forKey: key)
        }
    }

    func start() {
        let srv = LocalHTTPServer.shared
        srv.stop()
        let p = (try? srv.start(preferredPort: 8080)) ?? 0
        guard p > 0 else { return }
        port = p
        upload()
        running = true
    }

    func stop() {
        LocalHTTPServer.shared.stop()
        running = false
        port = 0
    }

    func upload() {
        let srv = LocalHTTPServer.shared
        for r in routes {
            let path = r.path.hasPrefix("/") ? r.path : "/" + r.path
            srv.register(path: path, contentType: r.contentType,
                         data: Data(r.body.utf8))
        }
    }

    static func localIP() -> String? {
        var result: String?
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }
        var ptr: UnsafeMutablePointer<ifaddrs>? = first
        while let p = ptr {
            let flags = Int32(p.pointee.ifa_flags)
            if let a = p.pointee.ifa_addr, a.pointee.sa_family == UInt8(AF_INET),
               (flags & IFF_LOOPBACK) == 0 {
                var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                let r = getnameinfo(a, socklen_t(a.pointee.sa_len),
                                    &host, socklen_t(host.count),
                                    nil, 0, NI_NUMERICHOST)
                if r == 0 { result = String(cString: host) }
            }
            ptr = p.pointee.ifa_next
        }
        return result
    }
}

@MainActor
struct MockServerView: View {
    @ObservedObject private var server = MockServer.shared
    @State private var editing: MockRoute?

    var body: some View {
        List {
            statusSection
            routesSection
        }
        .navigationTitle("Mock 服务")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editing) { r in
            MockRouteEditor(route: r) { updated in
                apply(updated)
            }
        }
    }

    // MARK: 状态

    private var statusSection: some View {
        Section {
            HStack(spacing: 10) {
                Circle()
                    .fill(server.running ? Color.green : Color.secondary.opacity(0.4))
                    .frame(width: 8, height: 8)
                Text(server.running ? "运行中" : "已停止").font(.subheadline)
                Spacer()
                Button(server.running ? "停止" : "启动") {
                    if server.running { server.stop() } else { server.start() }
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .font(.footnote)
            }

            if server.running {
                let ip = MockServer.localIP() ?? "127.0.0.1"
                VStack(alignment: .leading, spacing: 4) {
                    Text("访问地址").font(.caption).foregroundStyle(.secondary)
                    Text("http://\(ip):\(server.port)")
                        .font(.system(size: 13, design: .monospaced))
                        .textSelection(.enabled)
                    Text("同一 Wi-Fi 下的设备都能访问")
                        .font(.caption2).foregroundStyle(.tertiary)
                }
            }
        } header: {
            Text("服务")
        } footer: {
            Text("启动后把地址填进前端代码或 Postman，就能拿到你定义的响应。")
        }
    }

    // MARK: 路由

    private var routesSection: some View {
        Section {
            ForEach(server.routes) { r in
                routeRow(r)
            }
            Button {
                let r = MockRoute(path: "/api/new\(server.routes.count + 1)")
                server.routes.append(r)
                server.save()
                editing = r
            } label: {
                Label("添加路由", systemImage: "plus.circle")
            }
        } header: {
            Text("\(server.routes.count) 个接口")
        } footer: {
            Text("改完回到顶部重启服务，新路由才生效。")
        }
    }

    private func routeRow(_ r: MockRoute) -> some View {
        Button {
            editing = r
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text("GET")
                        .font(.system(size: 9, weight: .bold))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Color.green.opacity(0.15), in: Capsule())
                        .foregroundStyle(.green)
                    Text(r.path)
                        .font(.system(size: 12.5, design: .monospaced))
                        .foregroundStyle(.primary)
                    Spacer()
                }
                Text(r.body.replacingOccurrences(of: "\n", with: " ").prefix(60))
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
            .padding(.vertical, 2)
        }
        .swipeActions {
            Button(role: .destructive) {
                remove(r)
            } label: {
                Label("删除", systemImage: "trash")
            }
        }
    }

    private func remove(_ r: MockRoute) {
        server.routes.removeAll { $0.id == r.id }
        server.save()
        if server.running { server.upload() }
    }

    private func apply(_ updated: MockRoute) {
        if let i = server.routes.firstIndex(where: { $0.id == updated.id }) {
            server.routes[i] = updated
            server.save()
            if server.running { server.upload() }
        }
    }
}

@MainActor
struct MockRouteEditor: View {
    @State var route: MockRoute
    var onSave: (MockRoute) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("路径") {
                    TextField("/api/hello", text: $route.path)
                        .font(.system(size: 13, design: .monospaced))
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                }
                Section("响应体") {
                    TextEditor(text: $route.body)
                        .font(.system(size: 12, design: .monospaced))
                        .frame(minHeight: 180)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                }
                Section {
                    Button("格式化 JSON") { pretty() }
                }
            }
            .navigationTitle("编辑接口")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("保存") {
                        onSave(route)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
    }

    private func pretty() {
        guard let d = route.body.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: d),
              let out = try? JSONSerialization.data(
                withJSONObject: obj,
                options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]),
              let s = String(data: out, encoding: .utf8) else { return }
        route.body = s
    }
}
