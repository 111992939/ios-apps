import SwiftUI

@main
@MainActor
struct SideloadLiteApp: App {
    @StateObject private var store = SideloadStore.shared
    @Environment(\.scenePhase) private var scenePhase

    init() {
        // 必须在启动完成前注册后台任务
        RenewalScheduler.register()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active {
                        Task { await RenewalScheduler.checkOnForeground() }
                    } else if phase == .background {
                        RenewalScheduler.scheduleNext()
                    }
                }
                .onOpenURL { url in
                    handleIncoming(url)
                }
        }
    }

    /// 支持从「文件」App 分享 IPA 进来
    private func handleIncoming(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard url.pathExtension.lowercased() == "ipa" else { return }
        do {
            let (info, _) = try SideloadStore.shared.importIPA(from: url)
            SideloadStore.shared.log(.success, "已接收 \(info.name)，去列表点安装")
        } catch {
            SideloadStore.shared.log(.error, error.localizedDescription)
        }
    }
}

struct RootView: View {
    var body: some View {
        TabView {
            NavigationStack {
                LibraryView()
            }
            .tabItem {
                Label("App", systemImage: "square.stack.3d.down.right")
            }

            NavigationStack {
                SL_SettingsView()
            }
            .tabItem {
                Label("设置", systemImage: "gearshape")
            }
        }
    }
}
