import SwiftUI

/// macOS 风格的桌面外壳：菜单栏 + Finder 侧栏 + 主对话区
@MainActor
struct MacShell: View {
    @EnvironmentObject private var st: AppState
    @StateObject private var shell = ShellState.shared

    var body: some View {
        VStack(spacing: 0) {
            menuBar
            Divider()
            HStack(spacing: 0) {
                sidebar
                Divider()
                mainArea
            }
        }
        .background(Color(nsColorLike: 0.96))
    }

    // MARK: 顶部菜单栏

    private var menuBar: some View {
        HStack(spacing: 14) {
            // 红黄绿
            HStack(spacing: 7) {
                Circle().fill(Color(red: 1.0, green: 0.37, blue: 0.34)).frame(width: 12, height: 12)
                Circle().fill(Color(red: 1.0, green: 0.74, blue: 0.18)).frame(width: 12, height: 12)
                Circle().fill(Color(red: 0.16, green: 0.80, blue: 0.25)).frame(width: 12, height: 12)
            }

            Text(st.current?.name ?? "Lumo")
                .font(.system(size: 13, weight: .semibold))

            Spacer()

            Text(st.conversations.first { $0.id == st.currentID }?.title ?? "新对话")
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .lineLimit(1)

            Spacer()

            HStack(spacing: 12) {
                Button {
                    st.newConversation()
                } label: {
                    Image(systemName: "plus").font(.system(size: 13))
                }
                .buttonStyle(.plain)

                Button {
                    shell.showSettings = true
                } label: {
                    Image(systemName: "gearshape").font(.system(size: 13))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Color(nsColorLike: 0.92))
    }

    // MARK: 左侧边栏

    private var sidebar: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 1) {
                Text("会话")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.tertiary)
                    .padding(.horizontal, 10)
                    .padding(.top, 8)
                    .padding(.bottom, 4)

                ForEach(st.conversations.prefix(40)) { c in
                    Button {
                        st.switchTo(c.id)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: c.isPinned ? "pin.fill" : "bubble.left")
                                .font(.system(size: 10))
                                .foregroundStyle(c.isPinned ? .orange : .secondary)
                                .frame(width: 14)
                            Text(c.title)
                                .font(.system(size: 12))
                                .lineLimit(1)
                                .foregroundStyle(.primary)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            c.id == st.currentID
                            ? Color.accentColor.opacity(0.16)
                            : Color.clear,
                            in: RoundedRectangle(cornerRadius: 5))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 6)
        }
        .frame(width: 220)
        .background(Color(nsColorLike: 0.93))
    }

    // MARK: 主区

    private var mainArea: some View {
        NavigationStack { ChatView() }
    }
}

/// 外壳共享状态
@MainActor
final class ShellState: ObservableObject {
    static let shared = ShellState()
    @Published var showSettings = false
}

extension Color {
    /// 用 0-1 灰度造一个不依赖系统命名的颜色
    init(nsColorLike v: Double) {
        self.init(red: v, green: v, blue: v)
    }
}
