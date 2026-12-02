import SwiftUI
import UniformTypeIdentifiers

@MainActor
struct SL_SettingsView: View {
    @ObservedObject private var store = SideloadStore.shared
    @State private var testing = false
    @State private var testResult: String?
    @State private var showP12 = false
    @State private var showProv = false
    @State private var pendingP12: Data?
    @State private var profileName = ""


    @ViewBuilder
    private var backendSection: some View {
            Section {
                Picker("模式", selection: $store.config.mode) {
                    ForEach(BackendMode.allCases) { m in
                        Text(m.label).tag(m)
                    }
                }
                .onChange(of: store.config.mode) { _, _ in store.save() }

                TextField("服务地址", text: $store.config.url)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .keyboardType(.URL)

                SecureField("Token（可选）", text: $store.config.token)

                if store.config.mode == .altServer {
                    TextField("Apple ID", text: $store.config.appleID)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .keyboardType(.emailAddress)
                }
                if store.config.mode == .localOnly {
                    TextField("anisette 服务器", text: $store.config.anisetteURL)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .keyboardType(.URL)
                }

                Button {
                    Task { await test() }
                } label: {
                    HStack {
                        Label("测试连接", systemImage: "antenna.radiowaves.left.and.right")
                        Spacer()
                        if testing { ProgressView() }
                    }
                }
                .disabled(testing)

                if let r = testResult {
                    Text(r).font(.caption)
                        .foregroundStyle(r.contains("失败") || r.contains("无法")
                                         ? .red : .secondary)
                        .textSelection(.enabled)
                }
            } header: {
                Text("签名后端")
            } footer: {
                Text(footerText)
            }
    }

    @ViewBuilder
    private var certSection: some View {
            Section("证书") {
                if store.profiles.isEmpty {
                    Text("未导入").foregroundStyle(.secondary)
                }
                ForEach(store.profiles) { p in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(p.name).font(.subheadline)
                        Text("Team: \(p.teamID.isEmpty ? "?" : p.teamID)")
                            .font(.caption2).foregroundStyle(.secondary)
                        if let e = p.expiresAt {
                            Text("证书到期：\(e.formatted(date: .numeric, time: .omitted))")
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                }
                .onDelete { idx in
                    store.profiles.remove(atOffsets: idx); store.save()
                }

                Button {
                    showProv = true
                } label: { Label("导入 .mobileprovision", systemImage: "doc.badge.plus") }

                Button {
                    showP12 = true
                } label: { Label("导入 .p12", systemImage: "key.horizontal") }
            }
    }

    @ViewBuilder
    private var renewSection: some View {
            Section("续签") {
                Toggle("新导入 App 默认自动续签", isOn: $store.config.autoRenewDefault)
                    .onChange(of: store.config.autoRenewDefault) { _, _ in store.save() }

                Button {
                    RenewalScheduler.scheduleNext()
                } label: {
                    Label("重新安排后台任务", systemImage: "clock.arrow.circlepath")
                }
            }
    }

    @ViewBuilder
    private var diagSection: some View {
            Section("诊断") {
                NavigationLink {
                    LogView()
                } label: {
                    Label("运行日志（\(store.logs.count)）", systemImage: "text.alignleft")
                }
                Button {
                    Task { await RenewalScheduler.checkOnForeground() }
                } label: {
                    Label("立即检查过期", systemImage: "checkmark.shield")
                }
            }
    }

    @ViewBuilder
    private var aboutSection: some View {
            Section("关于") {
                row("版本", Bundle.main.infoDictionary?["CFBundleShortVersionString"]
                    as? String ?? "1.0")
                row("证书有效期", "7 天（免费开发者账号）")
                row("后台续签", "BGAppRefreshTask + 前台兜底 + 通知")
                row("依赖", "无第三方")
            }
        }
    }

    var body: some View {
        Form {
            backendSection
            certSection
            renewSection
            diagSection
            aboutSection
        }
        .navigationTitle("设置")
        .fileImporter(isPresented: $showProv,
                      allowedContentTypes: [UTType(filenameExtension: "mobileprovision") ?? .data])
        { result in
            if case .success(let u) = result, let first = u.first {
                let s = first.startAccessingSecurityScopedResource()
                defer { if s { first.stopAccessingSecurityScopedResource() } }
                if let d = try? Data(contentsOf: first) {
                    try? store.addProfile(p12: pendingP12, provision: d,
                                          name: first.deletingPathExtension().lastPathComponent)
                    pendingP12 = nil
                }
            }
        }
        .fileImporter(isPresented: $showP12,
                      allowedContentTypes: [UTType(filenameExtension: "p12") ?? .data])
        { result in
            if case .success(let u) = result, let first = u.first {
                let s = first.startAccessingSecurityScopedResource()
                defer { if s { first.stopAccessingSecurityScopedResource() } }
                if let d = try? Data(contentsOf: first) {
                    pendingP12 = d
                    store.log(.info, "已读取 p12，接着导入 .mobileprovision 以完成配置")
                }
            }
        }
    }

    private var footerText: String {
        switch store.config.mode {
        case .remoteSigner:
            return "把 IPA 上传到你自建的签名服务（POST /sign，multipart）。服务端返回 JSON：{manifest_url} 或签名后的 IPA。"
        case .altServer:
            return "填局域网内 AltServer 的地址，例如 http://192.168.1.10:6969。需要电脑与手机同一 Wi-Fi。"
        case .localOnly:
            return "SideStore 路线：需引入开源 AltSign。当前为接入点，未链接时会报错。"
        }
    }

    private func row(_ k: String, _ v: String) -> some View {
        HStack {
            Text(k); Spacer()
            Text(v).foregroundStyle(.secondary)
        }
    }

    private func test() async {
        testing = true
        testResult = nil
        let backend = BackendFactory.make(store.config)
        do {
            let r = try await backend.health()
            testResult = r
        } catch {
            testResult = "连接失败：\(error.localizedDescription)"
        }
        testing = false
    }
}

// MARK: - 日志

@MainActor
struct LogView: View {
    @ObservedObject private var store = SideloadStore.shared

    var body: some View {
        List {
            ForEach(store.logs) { l in
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: l.icon)
                        .foregroundStyle(color(l.level))
                        .font(.caption)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(l.text).font(.system(.caption, design: .monospaced))
                            .textSelection(.enabled)
                        Text(l.date.formatted(date: .omitted, time: .standard))
                            .font(.caption2).foregroundStyle(.tertiary)
                    }
                }
            }
        }
        .navigationTitle("日志")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    UIPasteboard.general.string = store.logs
                        .map { "[\($0.level.rawValue)] \($0.text)" }
                        .joined(separator: "\n")
                } label: { Image(systemName: "doc.on.doc") }
            }
        }
    }

    private func color(_ l: LogEntry.Level) -> Color {
        switch l {
        case .info: return .secondary
        case .warn: return .orange
        case .error: return .red
        case .success: return .green
        }
    }
}
