import SwiftUI

/// 插件总入口：市场 / 页面 / Node 宿主 / 本地插件 全在一页
@MainActor
struct PluginHubView: View {
    @EnvironmentObject private var st: AppState

    var body: some View {
        List {
            Section {
                NavigationLink {
                    DSHMarketView()
                } label: {
                    label("shippingbox.fill", .orange, "DSH 插件市场",
                          "8,000+ 个插件，可搜索安装")
                }

                NavigationLink {
                    NodeView()
                } label: {
                    label("Node 运行时", .teal,
                          "跑插件宿主 / 自定义脚本",
                          NodeRunner.shared.running ? "运行中" : "空闲")
                }

                NavigationLink {
                    PluginPageScreen()
                } label: {
                    label("插件页面", .purple,
                          "WebView 渲染插件界面")
                }
            } header: {
                Text("DSH 插件")
            } footer: {
                Text("装插件 → 市场里点「安装到 Lumo」→ 回这里启动 Node 宿主 → 工具会出现在对话里（dsh_ 前缀）")
            }

            Section {
                NavigationLink {
                    PluginsView()
                } label: {
                    label("puzzlepiece.extension.fill", .indigo,
                          "本地插件", "\(PluginStore.shared.plugins.count) 个")
                }
            } header: {
                Text("Lumo 插件")
            }
        }
        .navigationTitle("插件")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func label(_ icon: String, _ color: Color,
                       _ title: String, _ sub: String? = nil) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 15))
                .foregroundStyle(.white)
                .frame(width: 28, height: 28)
                .background(color, in: RoundedRectangle(cornerRadius: 7))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                if let sub {
                    Text(sub).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }
}
