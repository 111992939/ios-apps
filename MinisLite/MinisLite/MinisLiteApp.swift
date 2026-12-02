import SwiftUI

@main
@MainActor
struct MinisLiteApp: App {
    @StateObject private var state = AppState.shared

    var body: some Scene {
        WindowGroup {
            RootTabView()
                .environmentObject(state)
        }
    }
}

struct RootTabView: View {
    @EnvironmentObject var st: AppState
    @State private var tab = 0

    var body: some View {
        TabView(selection: $tab) {
            NavigationStack { ChatView() }
                .tabItem { Label("对话", systemImage: "bubble.left.and.bubble.right") }
                .tag(0)

            NavigationStack { ConsoleView() }
                .tabItem { Label("控制台", systemImage: "terminal") }
                .tag(1)

            NavigationStack { EditorView() }
                .tabItem { Label("代码", systemImage: "chevron.left.forwardslash.chevron.right") }
                .tag(2)

            NavigationStack { TasksView() }
                .tabItem { Label("任务", systemImage: "square.stack.3d.up") }
                .tag(3)

            SettingsView()
                .tabItem { Label("设置", systemImage: "gearshape") }
                .tag(4)
        }
    }
}
