import SwiftUI
import UniformTypeIdentifiers

@MainActor
struct SideloadSettingsView: View {
    @ObservedObject private var store = SideloadStore.shared
    @State private var testing = false
    @State private var testResult: String?
    @State private var showP12 = false
    @State private var showProv = false

    var body: some View {
        Form {
            backendSection
            certSection
            renewSection
            diagSection
            aboutSection
        }
        .navigationTitle("签名后端")
    }

    // MARK: 类型

    private var provType: UTType {
        UTType(filenameExtension: "mobileprovision") ?? .data
    }
    private var p12Type: UTType {
        UTType(filenameExtension: "p12") ?? .data
    }

    // MARK: 分区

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
                Text(r)
                    .font(.caption)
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
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(p.name).font(.subheadline.weight(.medium))
                        Spacer()
                        certBadge(p)
                    }
                    Text("Team: \(p.teamID.isEmpty ? "未识别" : p.teamID)")
                        .font(.caption2).foregroundStyle(.secondary)

                    HStack(spacing: 6) {
                        tag(p.p12Path.isEmpty ? "缺 p12" : "有 p12",
                            ok: !p.p12Path.isEmpty)
                        tag(p.provisionPath.isEmpty ? "缺描述文件" : "有描述文件",
                            ok: !p.provisionPath.isEmpty)
                    }
                    .padding(.top, 1)

                    if let e = p.expiresAt {
                        Text("到期 \(e.formatted(date: .abbreviated, time: .omitted))")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 2)
            }
            .onDelete { idx in
                store.profiles.remove(atOffsets: idx)
                store.save()
            }

            Button {
                pickProvision()
            } label: {
                Label("导入 .mobileprovision", systemImage: "doc.badge.plus")
            }

            Button {
                pickP12()
            } label: {
                Label("导入 .p12", systemImage: "key.horizontal")
            }
        }
    }

    @ViewBuilder
    private var renewSection: some View {
        Section("续签") {
            Toggle("新导入 App 默认自动续签",
                   isOn: $store.config.autoRenewDefault)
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

    // MARK: 辅助

    private var footerText: String {
        switch store.config.mode {
        case .remoteSigner:
            return "把 IPA 上传到你自建的签名服务（POST /sign，multipart）。服务端返回 JSON：{manifest_url} 或签名后的 IPA。"
        case .altServer:
            return "填局域网内 AltServer 的地址，例如 http://192.168.1.10:6969。需要电脑与手机同一 Wi-Fi。"
        case .localOnly:
            return "此模式需要额外集成开源的 AltSign 库，本版本未包含。有证书的话请直接用「万能签」签名，不需要在这里配置。"
        }
    }


    // MARK: 证书辅助

    @ViewBuilder
    private func certBadge(_ p: SigningProfile) -> some View {
        if let e = p.expiresAt {
            let days = Int(e.timeIntervalSinceNow / 86400)
            if days < 0 {
                badge("已过期", .red)
            } else if days <= 7 {
                badge("剩 \(days) 天", .orange)
            } else {
                badge("剩 \(days) 天", .green)
            }
        } else {
            badge("未知", .secondary)
        }
    }

    private func badge(_ text: String, _ color: Color) -> some View {
        Text(text)
            .font(.caption2.weight(.medium))
            .padding(.horizontal, 7).padding(.vertical, 2)
            .background(color.opacity(0.15), in: Capsule())
            .foregroundStyle(color)
    }

    private func tag(_ text: String, ok: Bool) -> some View {
        HStack(spacing: 3) {
            Image(systemName: ok ? "checkmark.circle.fill" : "circle.dashed")
                .font(.system(size: 8))
            Text(text).font(.system(size: 10))
        }
        .foregroundStyle(ok ? Color.green : Color.orange)
        .padding(.horizontal, 6).padding(.vertical, 2)
        .background((ok ? Color.green : Color.orange).opacity(0.12), in: Capsule())
    }

    private func row(_ k: String, _ v: String) -> some View {
        HStack {
            Text(k)
            Spacer()
            Text(v).foregroundStyle(.secondary)
        }
    }

    private func pickProvision() {
        FilePick.pick([.item]) { url in
            guard let url = url else { return }
            Task { @MainActor in
                let ext = url.pathExtension.lowercased()
                guard ext == "mobileprovision" || ext == "provisionprofile" || ext.isEmpty else {
                    store.log(.warn, "请选择 .mobileprovision（当前 \(ext)）")
                    return
                }
                guard let d = try? Data(contentsOf: url) else {
                    store.log(.error, "读取失败：\(url.lastPathComponent)")
                    return
                }
                let name = url.deletingPathExtension().lastPathComponent
                try? store.addProfile(p12: nil, provision: d, name: name)
            }
        }
    }

    private func pickP12() {
        FilePick.pick([.item]) { url in
            guard let url = url else { return }
            Task { @MainActor in
                let ext = url.pathExtension.lowercased()
                guard ext == "p12" || ext == "pfx" || ext.isEmpty else {
                    store.log(.warn, "请选择 .p12（当前 \(ext)）")
                    return
                }
                guard let d = try? Data(contentsOf: url) else {
                    store.log(.error, "读取失败：\(url.lastPathComponent)")
                    return
                }
                let name = url.deletingPathExtension().lastPathComponent
                try? store.addProfile(p12: d, provision: nil, name: name)
                store.log(.info, "接着导入 .mobileprovision 完成配对")
            }
        }
    }

    private func test() async {
        testing = true
        testResult = nil
        let backend = BackendFactory.make(store.config)
        do {
            testResult = try await backend.health()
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
                        Text(l.text)
                            .font(.system(.caption, design: .monospaced))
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
                } label: {
                    Image(systemName: "doc.on.doc")
                }
            }
        }
    }

    private func color(_ l: LogEntry.Level) -> Color {
        switch l {
        case .info:    return .secondary
        case .warn:    return .orange
        case .error:   return .red
        case .success: return .green
        }
    }
}
