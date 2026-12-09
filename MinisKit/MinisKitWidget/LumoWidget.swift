import WidgetKit
import SwiftUI

@available(iOS 16.1, *)
struct LumoWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: LumoActivityAttributes.self) { context in
            // 锁屏 / 横幅
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(LinearGradient(
                            colors: [Color(red: 0.49, green: 0.23, blue: 0.93),
                                     Color(red: 0.65, green: 0.55, blue: 0.98)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing))
                        .frame(width: 40, height: 40)
                    Image(systemName: "sparkle")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(.white)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(context.attributes.title)
                        .font(.system(size: 14, weight: .semibold))
                        .lineLimit(1)
                    HStack(spacing: 5) {
                        if context.state.round == 0 {
                            ProgressView().scaleEffect(0.6)
                        }
                        Text(context.state.status)
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        if context.state.round > 0 {
                            Text("· 第 \(context.state.round) 轮")
                                .font(.system(size: 10))
                                .foregroundStyle(.tertiary)
                        }
                    }
                }
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .activityBackgroundTint(Color.black.opacity(0.72))
            .activitySystemActionForegroundColor(.white)

        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    ZStack {
                        Circle()
                            .fill(LinearGradient(
                                colors: [Color(red: 0.49, green: 0.23, blue: 0.93),
                                         Color(red: 0.65, green: 0.55, blue: 0.98)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing))
                            .frame(width: 26, height: 26)
                        Image(systemName: "sparkle")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.white)
                    }
                }

                DynamicIslandExpandedRegion(.center) {
                    Text(context.attributes.title)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                }

                DynamicIslandExpandedRegion(.trailing) {
                    Text(context.state.model)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                DynamicIslandExpandedRegion(.bottom) {
                    HStack(spacing: 6) {
                        if context.state.round == 0 {
                            ProgressView().scaleEffect(0.5)
                        }
                        Text(context.state.status)
                            .font(.system(size: 12))
                            .lineLimit(1)
                        Spacer()
                        if context.state.round > 0 {
                            Text("第 \(context.state.round) 轮")
                                .font(.system(size: 10))
                                .foregroundStyle(.tertiary)
                        }
                    }
                }

            } compactLeading: {
                Image(systemName: "sparkle")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Color(red: 0.65, green: 0.55, blue: 0.98))

            } compactTrailing: {
                if context.state.round == 0 {
                    ProgressView().scaleEffect(0.45)
                } else {
                    Text("\(context.state.round)")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                }

            } minimal: {
                Image(systemName: "sparkle")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Color(red: 0.65, green: 0.55, blue: 0.98))
            }
            .keylineTint(Color(red: 0.49, green: 0.23, blue: 0.93))
        }
    }
}

@main
struct LumoWidgetBundle: WidgetBundle {
    @WidgetBundleBuilder
    var body: some Widget {
        LumoWidget()
    }
}
