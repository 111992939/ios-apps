import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var st: AppState
    @State private var editing: Provider?
    @State private var balance: String = ""
    @State private var checking = false

    var body: some View {
        NavigationStack {
            List {
                Section("Providers") {
                    ForEach(st.providers) { p in
                        Button {
                            editing = p
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(p.name).foregroundStyle(.primary)
                                    Text("\(p.kind.label) · \(p.model)")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if p.id == st.current?.id {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(.tint)
                                }
                            }
                        }
                    }
                    .onDelete { idx in
                        for i in idx { st.removeProvider(st.providers[i]) }
                    }

                    Menu {
                        ForEach(Provider.presets) { preset in
                            Button(preset.name) {
                                var p = preset
                                p.keyRef = UUID().uuidString
                                if p.id == preset.id { p.id = UUID() }
                                st.addProvider(p)
                            }
                        }
                    } label: {
                        Label("添加 Provider", systemImage: "plus.circle")
                    }
                }

                Section("余额") {
                    Button {
                        Task { await checkBalance() }
                    } label: {
                        HStack {
                            Label("查询 DeepSeek 余额", systemImage: "yensign.circle")
                            Spacer()
                            if checking { ProgressView() }
                        }
                    }
                    .disabled(checking)
                    if !balance.isEmpty {
                        Text(balance)
                            .font(.system(.footnote, design: .monospaced))
                            .textSelection(.enabled)
                    }
                }

                Section("关于") {
                    row("工具数量", "\(ToolRunner.specs.count)")
                    row("控制台", "JavaScriptCore 内置")
                    row("依赖", "无第三方")
                    row("版本", Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0")
                }
            }
            .navigationTitle("设置")
            .sheet(item: $editing) { p in
                ProviderEditor(provider: p)
                    .environmentObject(st)
            }
        }
    }

    private func row(_ k: String, _ v: String) -> some View {
        HStack {
            Text(k)
            Spacer()
            Text(v).foregroundStyle(.secondary)
        }
    }

    private func checkBalance() async {
        guard let p = st.current else { balance = "未选择 provider"; return }
        let key = st.apiKey(for: p)
        guard !key.isEmpty else { balance = "该 provider 未填 API Key"; return }
        checking = true
        balance = ""
        do {
            let r = try await LLMService.shared.deepseekBalance(key: key, baseURL: p.baseURL)
            if r.infos.isEmpty {
                balance = "无数据（available=\(r.available)）"
            } else {
                balance = r.infos.map {
                    "\($0.currency) 总 \($0.total)｜赠金 \($0.granted)｜充值 \($0.toppedUp)"
                }.joined(separator: "\n") + "\n状态: \(r.available ? "可用" : "不可用")"
            }
        } catch {
            balance = "查询失败：\(error.localizedDescription)"
        }
        checking = false
    }
}

// MARK: - Provider 编辑器

struct ProviderEditor: View {
    @EnvironmentObject var st: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var p: Provider
    @State private var key: String = ""

    init(provider: Provider) {
        _p = State(initialValue: provider)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("基本信息") {
                    TextField("名称", text: $p.name)
                    Picker("协议", selection: $p.kind) {
                        ForEach(ProviderKind.allCases) { k in
                            Text(k.label).tag(k)
                        }
                    }
                    TextField("Base URL", text: $p.baseURL)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .keyboardType(.URL)
                    TextField("模型", text: $p.model)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                }

                Section("API Key") {
                    SecureField("sk-…", text: $key)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                    Text("存于系统 Keychain，不写入 UserDefaults")
                        .font(.caption).foregroundStyle(.secondary)
                }

                Section {
                    Button("保存") { save() }
                    if st.providers.contains(where: { $0.id == p.id }) {
                        Button("删除", role: .destructive) {
                            st.removeProvider(p)
                            dismiss()
                        }
                    }
                }
            }
            .navigationTitle(p.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { dismiss() }
                }
            }
            .onAppear { key = st.apiKey(for: p) }
        }
    }

    private func save() {
        if !key.isEmpty { st.setAPIKey(key, for: p) }
        if st.providers.contains(where: { $0.id == p.id }) {
            st.update(p)
        } else {
            st.addProvider(p)
        }
        if st.currentProviderID == nil { st.currentProviderID = p.id }
        dismiss()
    }
}
