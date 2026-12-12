import SwiftUI

/// 动态壁纸：不消耗网络、不需要资源文件，纯 SwiftUI 绘制
enum LiveStyle: String, CaseIterable, Identifiable {
    case none
    case aurora
    case bubbles
    case stars
    case custom

    var id: String { rawValue }

    var label: String {
        switch self {
        case .none:    return "关闭"
        case .aurora:  return "极光"
        case .bubbles: return "气泡"
        case .stars:   return "星空"
        case .custom:  return "自定义"
        }
    }

    var icon: String {
        switch self {
        case .none:    return "slash.circle"
        case .aurora:  return "waveform.path"
        case .bubbles: return "circle.circle"
        case .stars:   return "sparkles"
        case .custom:  return "film"
        }
    }
}

struct LiveWallpaper: View {
    let style: LiveStyle
    let intensity: Double        // 0.3 - 1.0
    let tint: Color

    var body: some View {
        switch style {
        case .none:    EmptyView()
        case .aurora:  AuroraWall(tint: tint, intensity: intensity)
        case .bubbles: BubblesWall(tint: tint, intensity: intensity)
        case .stars:   StarsWall(intensity: intensity)
        case .custom:  EmptyView()   // 由 ChatView 用 MediaWallpaper 渲染
        }
    }
}

// MARK: - 极光

private struct AuroraWall: View {
    let tint: Color
    let intensity: Double

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 20.0)) { ctx in
            let t = ctx.date.timeIntervalSince1970
            GeometryReader { geo in
                let w = geo.size.width
                let h = geo.size.height

                ZStack {
                    LinearGradient(
                        colors: [
                            Color(red: 0.04, green: 0.05, blue: 0.11),
                            Color(red: 0.02, green: 0.03, blue: 0.07)
                        ],
                        startPoint: .top, endPoint: .bottom)

                    orb(w: w, h: h, t: t,
                        base: tint, amp: 0.16, speed: 0.11,
                        cx: 0.28, cy: 0.30, r: 0.55)
                    orb(w: w, h: h, t: t,
                        base: .purple, amp: 0.20, speed: 0.07,
                        cx: 0.72, cy: 0.42, r: 0.62)
                    orb(w: w, h: h, t: t,
                        base: .cyan, amp: 0.14, speed: 0.09,
                        cx: 0.50, cy: 0.72, r: 0.50)
                }
                .blur(radius: 46)
                .opacity(intensity)
            }
        }
        .ignoresSafeArea()
    }

    private func orb(w: CGFloat, h: CGFloat, t: Double,
                     base: Color, amp: Double, speed: Double,
                     cx: Double, cy: Double, r: Double) -> some View {
        let dx = sin(t * speed * 2 * .pi) * amp
        let dy = cos(t * speed * 1.6 * 2 * .pi) * amp
        return Circle()
            .fill(
                RadialGradient(
                    colors: [base.opacity(0.75), base.opacity(0.0)],
                    center: .center,
                    startRadius: 0,
                    endRadius: min(w, h) * r))
            .frame(width: min(w, h) * r * 2, height: min(w, h) * r * 2)
            .position(x: w * (cx + dx), y: h * (cy + dy))
    }
}

// MARK: - 气泡

private struct BubblesWall: View {
    let tint: Color
    let intensity: Double

    private struct Bubble {
        let x: Double
        let size: Double
        let speed: Double
        let phase: Double
        let opacity: Double
    }

    private let bubbles: [Bubble] = (0..<18).map { i in
        Bubble(x: Double((i * 37) % 100) / 100.0,
               size: 22 + Double((i * 53) % 70),
               speed: 0.012 + Double((i * 17) % 20) / 1400.0,
               phase: Double((i * 29) % 100) / 100.0,
               opacity: 0.10 + Double((i * 13) % 30) / 130.0)
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 20.0)) { ctx in
            let t = ctx.date.timeIntervalSince1970
            GeometryReader { geo in
                let w = geo.size.width
                let h = geo.size.height
                ZStack {
                    LinearGradient(
                        colors: [
                            Color(red: 0.05, green: 0.07, blue: 0.13),
                            Color(red: 0.02, green: 0.03, blue: 0.06)
                        ],
                        startPoint: .top, endPoint: .bottom)

                    ForEach(Array(bubbles.enumerated()), id: \.offset) { _, b in
                        let prog = (t * b.speed + b.phase).truncatingRemainder(dividingBy: 1.0)
                        Circle()
                            .fill(tint.opacity(b.opacity * intensity))
                            .frame(width: b.size, height: b.size)
                            .position(x: w * b.x + sin(t * 0.6 + b.phase * 6) * 12,
                                      y: h * (1.15 - prog * 1.3))
                    }
                }
            }
        }
        .ignoresSafeArea()
    }
}

// MARK: - 星空

private struct StarsWall: View {
    let intensity: Double

    private struct Star {
        let x: Double
        let y: Double
        let size: Double
        let phase: Double
    }

    private let stars: [Star] = (0..<90).map { i in
        Star(x: Double((i * 73) % 100) / 100.0,
             y: Double((i * 41) % 100) / 100.0,
             size: 1 + Double((i * 7) % 3),
             phase: Double((i * 19) % 100) / 100.0)
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 12.0)) { ctx in
            let t = ctx.date.timeIntervalSince1970
            GeometryReader { geo in
                ZStack {
                    LinearGradient(
                        colors: [
                            Color(red: 0.02, green: 0.03, blue: 0.08),
                            Color(red: 0.05, green: 0.04, blue: 0.12)
                        ],
                        startPoint: .top, endPoint: .bottom)

                    ForEach(Array(stars.enumerated()), id: \.offset) { _, s in
                        let tw = 0.35 + 0.65 * abs(sin(t * 0.7 + s.phase * 6.28))
                        Circle()
                            .fill(Color.white.opacity(tw * intensity * 0.7))
                            .frame(width: s.size, height: s.size)
                            .position(x: geo.size.width * s.x,
                                      y: geo.size.height * s.y)
                    }
                }
            }
        }
        .ignoresSafeArea()
    }
}
