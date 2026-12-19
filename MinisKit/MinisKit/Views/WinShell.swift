import SwiftUI

/// Windows 95 风格的横屏桌面外壳
@MainActor
struct WinShell: View {
    var isXP: Bool = false
    @EnvironmentObject private var st: AppState
    @State private var now = Date()

    // 来自 jdan/98.css 的配色
    private let face = Color(red: 0xC0/255, green: 0xC0/255, blue: 0xC0/255)      // #c0c0c0
    private let buttonFace = Color(red: 0xDF/255, green: 0xDF/255, blue: 0xDF/255)  // #dfdfdf
    private let light = Color.white                                                 // #ffffff
    private let dark = Color(red: 0x80/255, green: 0x80/255, blue: 0x80/255)        // #808080
    private let frame = Color(red: 0x0A/255, green: 0x0A/255, blue: 0x0A/255)       // #0a0a0a
    private let titleBlue = Color(red: 0x00/255, green: 0x00/255, blue: 0x80/255)   // #000080
    private let titleLight = Color(red: 0x10/255, green: 0x84/255, blue: 0xD0/255)  // #1084d0

    var body: some View {
        VStack(spacing: 0) {
            titleBar
            HStack(spacing: 0) {
                sidebar
                bevelDivider
                NavigationStack { ChatView() }
            }
            taskbar
        }
        .background(face)
        .onReceive(Timer.publish(every: 30, on: .main, in: .common).autoconnect()) { _ in
            now = Date()
        }
    }

    // MARK: 标题栏

    private var titleBar: some View {
        HStack(spacing: 8) {
            Text("Lumo — ")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(.white)
            Text(st.conversations.first { $0.id == st.currentID }?.title ?? "新对话")
                .font(.system(size: 13))
                .foregroundStyle(.white.opacity(0.92))
                .lineLimit(1)
            Spacer()

            // 最小化 / 最大化 / 关闭
            HStack(spacing: 2) {
                winBtn("_")
                winBtn("□")
                winBtn("×")
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(
            LinearGradient(colors: [titleBlue, titleLight],
                           startPoint: .leading, endPoint: .trailing))
    }

    private func winBtn(_ t: String) -> some View {
        Text(t)
            .font(.system(size: 11, weight: .bold))
            .foregroundStyle(.black)
            .frame(width: 20, height: 18)
            .background(buttonFace)
            .overlay(Rectangle().stroke(light, lineWidth: 1.5))
            .overlay(Rectangle().stroke(frame.opacity(0.7), lineWidth: 0.5))
            .shadow(color: frame.opacity(0.4), radius: 0, x: 1, y: 1)
    }

    // MARK: 侧栏

    private var sidebar: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                Text("会话")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 8)
                    .padding(.top, 6)

                ForEach(st.conversations.prefix(40)) { c in
                    Button {
                        st.switchTo(c.id)
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: c.isPinned ? "pin.fill" : "doc.text")
                                .font(.system(size: 10))
                            Text(c.title)
                                .font(.system(size: 12))
                                .lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .foregroundStyle(c.id == st.currentID ? .white : .black)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(c.id == st.currentID
                                    ? Color(red: 0, green: 0, blue: 0.5)
                                    : Color.clear)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 4)
        }
        .frame(width: 210)
        .background(face)
    }

    private var bevelDivider: some View {
        Rectangle()
            .fill(dark)
            .frame(width: 1)
    }

    // MARK: 任务栏

    private var taskbar: some View {
        HStack(spacing: 6) {
            HStack(spacing: 4) {
                Image(systemName: "square.grid.2x2.fill")
                    .font(.system(size: 11))
                Text("开始")
                    .font(.system(size: 12, weight: .bold, design: .rounded))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(
                isXP
                ? AnyShapeStyle(LinearGradient(
                    colors: [Color(red: 0.45, green: 0.80, blue: 0.35),
                             Color(red: 0.25, green: 0.65, blue: 0.20)],
                    startPoint: .top, endPoint: .bottom))
                : AnyShapeStyle(face),
                in: RoundedRectangle(cornerRadius: isXP ? 5 : 0, style: .continuous))
            .foregroundStyle(isXP ? .white : .black)
            .overlay {
                RoundedRectangle(cornerRadius: isXP ? 5 : 0, style: .continuous)
                    .stroke(isXP ? Color.white.opacity(0.45) : light, lineWidth: 1)
            }

            Spacer()

            // 托盘
            HStack(spacing: 8) {
                Image(systemName: "wifi").font(.system(size: 11))
                Image(systemName: "battery.75").font(.system(size: 11))
                Text(now, style: .time)
                    .font(.system(size: 12, design: .monospaced))
            }
            .foregroundStyle(.black)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .background(
            isXP
            ? AnyShapeStyle(LinearGradient(
                colors: [Color(red: 0.16, green: 0.40, blue: 0.85),
                         Color(red: 0.08, green: 0.25, blue: 0.65)],
                startPoint: .top, endPoint: .bottom))
            : AnyShapeStyle(face))
        .overlay(alignment: .top) { Rectangle().fill(Color.white.opacity(0.3)).frame(height: 1) }
    }
}
