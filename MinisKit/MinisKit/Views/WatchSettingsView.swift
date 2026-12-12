import SwiftUI

/// Apple Watch 同步页：把手机端配置好的模型密钥一键推到手表
struct WatchSettingsView: View {
    @EnvironmentObject var st: AppState
    @ObservedObject private var watch = PhoneWatchBridge.shared

    var body: some View {
        List {
            Section {
                Button {
                    watch.pushConfig()
                } label: {
                    HStack {
                        Label("同步密钥到手表", systemImage: "arrow.up.circle.fill")
                        Spacer()
                        if watch.watchInstalled {
                            Image(systemName: "applewatch")
                                .foregroundStyle(.tint)
                        }
                    }
                }

                HStack {
                    Text("状态")
                    Spacer()
                    Text(watch.state)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                HStack {
                    Text("配对")
                    Spacer()
                    Text(watch.watchPaired ? "已配对" : "未检测到手表")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                if let t = watch.syncedAt {
                    HStack {
                        Text("上次同步")
                        Spacer()
                        Text(t, style: .time)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("一键同步")
            } footer: {
                Text("手表连着手机时用它回答问题；手机不在附近，手表会用同步过去的密钥自己发请求。")
            }

            Section("会同步什么") {
                ForEach(st.providers) { p in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(p.name)
                            Text(p.model)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if st.apiKey(for: p).isEmpty {
                            Text("无密钥")
                                .font(.caption2)
                                .foregroundStyle(.orange)
                        } else {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                                .font(.footnote)
                        }
                    }
                }
                if st.providers.isEmpty {
                    Text("还没有 Provider")
                        .foregroundStyle(.secondary)
                }
            }

            Section {
                Text("手表端：Lumo → 第三个页签「模型」可以查看已同步的模型、切换当前使用的模型，或清除密钥。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Apple Watch")
        .navigationBarTitleDisplayMode(.inline)
    }
}
