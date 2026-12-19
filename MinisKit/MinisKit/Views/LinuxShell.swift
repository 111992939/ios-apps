import SwiftUI

/// Linux 终端风格外壳：黑底绿字 + 等宽
@MainActor
struct LinuxShell: View {
    @EnvironmentObject private var st: AppState
    @State private var tab = 0

    private let bg = Color(red: 0.03, green: 0.035, blue: 0.04)
    private let fg = Color(red: 0.75, green: 0.95, blue: 0.75)
    private let green = Color(red: 0.35, green: 0.90, blue: 0.45)

    var body: some View {
        VStack(spacing: 0) {
            // 顶栏
            HStack(spacing: 6) {
                Text("lumo@iphone")
                    .foregroundStyle(green)
                Text(":")
                    .foregroundStyle(fg)
                Text("~")
                    .foregroundStyle(Color(red: 0.4, green: 0.6, blue: 0.95))
                Spacer()
                Text(NSDate().description(with: nil).prefix(16))
                    .foregroundStyle(fg.opacity(0.6))
            }
            .font(.system(size: 11, design: .monospaced))
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color(red: 0.09, green: 0.10, blue: 0.11))

            Divider().overlay(green.opacity(0.3))

            // 内容
            Group {
                switch tab {
                case 0: NavigationStack { ChatView() }
                case 1: NavigationStack { EngineView() }
                case 2: NavigationStack { PythonREPLView() }
                default: NavigationStack { SettingsHubView() }
                }
            }

            Divider().overlay(green.opacity(0.3))

            // 底部 tab 条
            HStack(spacing: 0) {
                tabButton(0, "chat", "对话")
                tabButton(1, "cpu", "引擎")
                tabButton(2, "terminal", "Python")
                tabButton(3, "gearshape", "设置")
            }
            .padding(.vertical, 6)
            .background(Color(red: 0.09, green: 0.10, blue: 0.11))
        }
        .background(bg)
        .preferredColorScheme(.dark)
        .tint(green)
        .ignoresSafeArea(.keyboard, edges: .bottom)
    }

    private func tabButton(_ i: Int, _ icon: String, _ title: String) -> some View {
        Button {
            tab = i
        } label: {
            VStack(spacing: 2) {
                Image(systemName: icon)
                    .font(.system(size: 13))
                Text(title)
                    .font(.system(size: 9, design: .monospaced))
            }
            .foregroundStyle(tab == i ? green : fg.opacity(0.45))
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
    }
}
