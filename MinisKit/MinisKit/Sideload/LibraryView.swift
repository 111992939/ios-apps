import SwiftUI
import UniformTypeIdentifiers

@MainActor
struct LibraryView: View {
    @ObservedObject private var store = SideloadStore.shared
    @State private var showImporter = false
    @State private var pendingInfo: IPAInfo?
    @State private var pendingURL: URL?
    @State private var showConfirm = false
    @State private var newBundleID = ""

    var body: some View {
        List {
            if store.busy {
                Section {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text(store.status.isEmpty ? "处理中…" : store.status)
                            .font(.footnote)
                    }
                }
            }

            if store.apps.isEmpty {
                Section {
                    ContentUnavailableView(
                        "还没有 App",
                        systemImage: "square.stack.3d.down.right",
                        description: Text("点右上角 + 导入 IPA，或用文件 App 分享到本 App"))
                }
            }

            Section {
                ForEach(store.apps) { app in
                    AppRow(app: app, store: store)
                }
                .onDelete { idx in
                    for i in idx { store.remove(store.apps[i]) }
                }
            } header: {
                if !store.apps.isEmpty {
                    Text("共 \(store.apps.count) 个 · 免费证书 7 天有效")
                }
            }

            Section("批量") {
                Button {
                    Task { await store.renewAllExpiring() }
                } label: {
                    Label("立即续签所有临期 App", systemImage: "arrow.triangle.2.circlepath")
                }
                .disabled(store.busy || store.apps.isEmpty)

                Button {
                    Task { await RenewalScheduler.checkOnForeground() }
                } label: {
                    Label("手动检查并续签", systemImage: "checkmark.shield")
                }
                .disabled(store.busy)
            }
        }
        .navigationTitle("侧载")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    pickIPA()
                } label: { Image(systemName: "plus") }
            }
        }
        .sheet(isPresented: $showConfirm) {
            if let info = pendingInfo, let url = pendingURL {
                ConfirmSheet(info: info, ipaURL: url, bundleID: $newBundleID,
                             store: store) {
                    showConfirm = false
                }
            }
        }
    }

    private func pickIPA() {
        FilePick.pick([.item]) { url in
            guard let src = url else { return }
            Task { @MainActor in
                let ext = src.pathExtension.lowercased()
                guard ext == "ipa" || ext.isEmpty else {
                    store.log(.warn, "这不是 .ipa 文件（\(ext)）")
                    return
                }
                do {
                    let (info, dst) = try store.importIPA(from: src)
                    store.addToLibrary(info: info, url: dst)
                } catch {
                    store.log(.error, error.localizedDescription)
                }
            }
        }
    }
}

// MARK: - 行

@MainActor
struct AppRow: View {
    let app: SignedApp
    @ObservedObject var store: SideloadStore

    var body: some View {
        HStack(spacing: 12) {
            icon
                .frame(width: 52, height: 52)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(Color.primary.opacity(0.06), lineWidth: 0.5)
                }
                .shadow(color: .black.opacity(0.08), radius: 4, y: 2)

            VStack(alignment: .leading, spacing: 3) {
                Text(app.name).font(.headline)
                Text("\(app.version) · \(app.bundleID)")
                    .font(.caption2).foregroundStyle(.secondary)
                    .lineLimit(1)
                if app.installed {
                    progressBar
                        .padding(.top, 1)
                }

                HStack(spacing: 6) {
                    Text(app.installed ? RemainingBadge.text(app) : "待安装")
                        .font(.caption2.weight(.medium))
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(RemainingBadge.color(app).opacity(0.15),
                                    in: Capsule())
                        .foregroundStyle(RemainingBadge.color(app))
                    if app.autoRenew {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.caption2).foregroundStyle(.green)
                    }
                    if let e = app.lastError {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.caption2).foregroundStyle(.orange)
                    }
                }
            }

            Spacer()

            if app.installed {
                Button {
                    Task { await store.renew(app) }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.borderless)
                .disabled(store.busy)
            } else {
                Button {
                    Task { await install(app) }
                } label: {
                    Text("安装")
                        .font(.system(size: 12, weight: .semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.accentColor, in: Capsule())
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
                .disabled(store.busy)
            }
        }
        .padding(.vertical, 2)
        .contextMenu {
            if !app.installed {
                Button {
                    Task { await install(app) }
                } label: { Label("安装这个 App", systemImage: "square.and.arrow.down") }
            }
            Button {
                Task { await store.renew(app) }
            } label: { Label("立即续签", systemImage: "arrow.clockwise") }
            Button {
                var a = app
                a.autoRenew.toggle()
                if let i = store.apps.firstIndex(where: { $0.id == app.id }) {
                    store.apps[i] = a
                    store.save()
                    SideloadStore.shared.scheduleNotifications()
                }
            } label: {
                Label(app.autoRenew ? "关闭自动续签" : "开启自动续签",
                      systemImage: app.autoRenew ? "bell.slash" : "bell")
            }
            if let e = app.lastError {
                Button {
                    UIPasteboard.general.string = e
                } label: { Label("复制错误信息", systemImage: "doc.on.doc") }
            }
        }
    }

    /// 安装：先征求同意，再交给签名工具
    private func install(_ app: SignedApp) async {
        let url = store.root.appendingPathComponent(app.ipaPath)
        guard FileManager.default.fileExists(atPath: url.path) else {
            store.log(.error, "IPA 文件丢失，请重新导入")
            return
        }
        let answer = await AskBus.shared.ask(AskBus.Question(
            prompt: """
            要安装「\(app.name)」吗？

            iOS 不允许 App 自己安装 App。点「允许」后会弹出分享面板，选「万能签」完成签名安装。
            """,
            options: ["允许", "取消"],
            multiSelect: false,
            allowOther: false))

        guard answer == "允许" else {
            store.log(.info, "已取消安装 \(app.name)")
            return
        }
        ShareBus.shared.share(url)
    }

    private var progressBar: some View {
        let ratio = max(0, min(1, app.remaining / (7 * 86400)))
        return GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color(.tertiarySystemFill))
                Capsule().fill(RemainingBadge.color(app))
                    .frame(width: max(2, g.size.width * ratio))
            }
        }
        .frame(height: 3)
    }

    @ViewBuilder
    private var icon: some View {
        if let u = store.iconURL(app.iconFile),
           let img = UIImage(contentsOfFile: u.path) {
            Image(uiImage: img).resizable().scaledToFill()
        } else {
            Image(systemName: "app.fill")
                .resizable().scaledToFit().padding(8)
                .foregroundStyle(.secondary)
                .background(.quaternary)
        }
    }
}

enum RemainingBadge {
    static func text(_ a: SignedApp) -> String {
        a.isExpired ? "已过期" : "剩 \(a.daysLeft) 天"
    }
    static func color(_ a: SignedApp) -> Color {
        if a.isExpired { return .red }
        if a.isExpiringSoon { return .orange }
        return .green
    }
}

// MARK: - 确认页

@MainActor
struct ConfirmSheet: View {
    let info: IPAInfo
    let ipaURL: URL
    @Binding var bundleID: String
    @ObservedObject var store: SideloadStore
    var onDismiss: () -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("App") {
                    row("名称", info.name)
                    row("版本", "\(info.version) (\(info.build))")
                    row("原始 Bundle ID", info.bundleID)
                    row("最低系统", info.minOS)
                }

                Section {
                    TextField("Bundle ID", text: $bundleID)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .font(.system(.body, design: .monospaced))
                } header: {
                    Text("签名用 Bundle ID")
                } footer: {
                    Text("免费证书每 7 天过期，续签需要一个未被占用的 ID。加后缀可避免冲突。")
                }

                Section {
                    Button {
                        let id = bundleID
                        dismiss()
                        Task {
                            await store.signAndInstall(
                                ipaURL: ipaURL, info: info, bundleIDOverride: id)
                        }
                    } label: {
                        Label("签名并安装", systemImage: "checkmark.seal")
                    }
                }
            }
            .navigationTitle("准备安装")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { dismiss(); onDismiss() }
                }
            }
        }
    }

    private func row(_ k: String, _ v: String) -> some View {
        HStack {
            Text(k)
            Spacer()
            Text(v).foregroundStyle(.secondary).lineLimit(1)
        }
    }
}
