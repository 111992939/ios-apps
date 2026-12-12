import SwiftUI

/// 动态壁纸：纯 SwiftUI 绘制，不依赖资源文件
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
    let intensity: Double
    let tint: Color

    var body: some View {
        Group {
            switch style {
            case .aurora:  AuroraWall(tint: tint, intensity: intensity)
            case .bubbles: BubblesWall(tint: tint, intensity: intensity)
            case .stars:   StarsWall(intensity: intensity)
            default:       EmptyView()
            }
        }
    }
}

// MARK: - 极光

private struct AuroraWall: View {
    let tint: Color
    let intensity: Double

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.06)) { ctx in
            let t: CGFloat = CGFloat(ctx.date.timeIntervalSince1970)
            GeometryReader { geo in
                let w: CGFloat = geo.size.width
                let h: CGFloat = geo.size.height
                let side: CGFloat = min(w, h)

                ZStack {
                    Color(red: 0.04, green: 0.05, blue: 0.11)

                    blob(color: tint, side: side * 1.15,
                         x: w * 0.28 + sin(t * 0.4) * 45,
                         y: h * 0.30 + cos(t * 0.3) * 35)

                    blob(color: .purple, side: side * 1.35,
                         x: w * 0.74 + sin(t * 0.26) * 55,
                         y: h * 0.44 + cos(t * 0.36) * 42)

                    blob(color: .cyan, side: side * 1.00,
                         x: w * 0.50 + sin(t * 0.33) * 38,
                         y: h * 0.76 + cos(t * 0.28) * 28)
                }
                .blur(radius: 52)
                .opacity(intensity)
            }
        }
        .ignoresSafeArea()
    }

    private func blob(color: Color, side: CGFloat,
                      x: CGFloat, y: CGFloat) -> some View {
        Circle()
            .fill(color.opacity(0.55))
            .frame(width: side, height: side)
            .position(x: x, y: y)
    }
}

// MARK: - 气泡

private struct BubblesWall: View {
    let tint: Color
    let intensity: Double

    private struct Item {
        let x: Double
        let size: CGFloat
        let speed: Double
        let phase: Double
        let alpha: Double
    }

    private let items: [Item] = (0..<16).map { i in
        Item(x: Double((i * 37) % 100) / 100.0,
             size: CGFloat(24 + (i * 53) % 64),
             speed: 0.010 + Double((i * 17) % 18) / 1600.0,
             phase: Double((i * 29) % 100) / 100.0,
             alpha: 0.10 + Double((i * 13) % 28) / 120.0)
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.06)) { ctx in
            let t: Double = ctx.date.timeIntervalSince1970
            GeometryReader { geo in
                let w: CGFloat = geo.size.width
                let h: CGFloat = geo.size.height

                ZStack {
                    Color(red: 0.05, green: 0.07, blue: 0.13)
                    ForEach(0..<items.count, id: \.self) { idx in
                        bubble(items[idx], t: t, w: w, h: h)
                    }
                }
            }
        }
        .ignoresSafeArea()
    }

    private func bubble(_ b: Item, t: Double,
                        w: CGFloat, h: CGFloat) -> some View {
        let raw: Double = t * b.speed + b.phase
        let prog: Double = raw - floor(raw)
        let sway: CGFloat = CGFloat(sin(t * 0.6 + b.phase * 6) * 12)
        let px: CGFloat = w * CGFloat(b.x) + sway
        let py: CGFloat = h * CGFloat(1.15 - prog * 1.3)
        let alpha: Double = b.alpha * intensity

        return Circle()
            .fill(tint.opacity(alpha))
            .frame(width: b.size, height: b.size)
            .position(x: px, y: py)
    }
}

// MARK: - 星空

private struct StarsWall: View {
    let intensity: Double

    private struct Item {
        let x: Double
        let y: Double
        let size: CGFloat
        let phase: Double
    }

    private let items: [Item] = (0..<80).map { i in
        Item(x: Double((i * 73) % 100) / 100.0,
             y: Double((i * 41) % 100) / 100.0,
             size: CGFloat(1 + (i * 7) % 3),
             phase: Double((i * 19) % 100) / 100.0)
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.08)) { ctx in
            let t: Double = ctx.date.timeIntervalSince1970
            GeometryReader { geo in
                let w: CGFloat = geo.size.width
                let h: CGFloat = geo.size.height

                ZStack {
                    Color(red: 0.02, green: 0.03, blue: 0.08)
                    ForEach(0..<items.count, id: \.self) { idx in
                        star(items[idx], t: t, w: w, h: h)
                    }
                }
            }
        }
        .ignoresSafeArea()
    }

    private func star(_ s: Item, t: Double,
                      w: CGFloat, h: CGFloat) -> some View {
        let wave: Double = abs(sin(t * 0.7 + s.phase * 6.28))
        let alpha: Double = (0.35 + 0.65 * wave) * intensity * 0.7

        return Circle()
            .fill(Color.white.opacity(alpha))
            .frame(width: s.size, height: s.size)
            .position(x: w * CGFloat(s.x), y: h * CGFloat(s.y))
    }
}
