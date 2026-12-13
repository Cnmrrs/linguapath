import ActivityKit
import WidgetKit
import SwiftUI

struct LessonLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: LessonActivityAttributes.self) { context in
            LiveActivityLockScreenView(context: context)
                .activityBackgroundTint(Color.black.opacity(0.75))
                .activitySystemActionForegroundColor(.white)
                .widgetURL(URL(string: "linguapath://lesson"))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 6) {
                        Text(context.attributes.targetFlag).font(.title2)
                        Image(systemName: context.attributes.skillIcon).foregroundStyle(widgetBrand)
                    }
                    .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Label("\(context.state.streak)", systemImage: "flame.fill")
                        .font(.headline)
                        .foregroundStyle(widgetFlame)
                        .padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(context.attributes.title).font(.headline).lineLimit(1)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 6) {
                        if context.state.mode == .lesson {
                            ProgressView(value: Double(context.state.completed), total: Double(max(1, context.state.total)))
                                .tint(widgetBrand)
                            HStack {
                                Text(context.state.status).font(.caption)
                                Spacer()
                                Text("\(context.state.completed)/\(context.state.total) · +\(context.state.xp) XP").font(.caption.bold())
                            }
                        } else if let deadline = context.state.deadline {
                            HStack {
                                Text(context.state.status).font(.caption).lineLimit(2)
                                Spacer()
                                Text(timerInterval: Date()...max(deadline, Date()), countsDown: true)
                                    .font(.title3.monospacedDigit().bold())
                                    .foregroundStyle(widgetFlame)
                                    .multilineTextAlignment(.trailing)
                                    .frame(width: 90)
                            }
                        }
                    }
                }
            } compactLeading: {
                Text(context.attributes.targetFlag)
            } compactTrailing: {
                if context.state.mode == .lesson {
                    Text("\(context.state.completed)/\(context.state.total)").font(.caption.bold()).foregroundStyle(widgetBrand)
                } else if let deadline = context.state.deadline {
                    Text(timerInterval: Date()...max(deadline, Date()), countsDown: true)
                        .monospacedDigit()
                        .font(.caption.bold())
                        .foregroundStyle(widgetFlame)
                        .frame(width: 48)
                }
            } minimal: {
                Image(systemName: context.state.mode == .lesson ? context.attributes.skillIcon : "flame.fill")
                    .foregroundStyle(context.state.mode == .lesson ? widgetBrand : widgetFlame)
            }
            .widgetURL(URL(string: "linguapath://lesson"))
            .keylineTint(widgetBrand)
        }
    }
}

struct LiveActivityLockScreenView: View {
    let context: ActivityViewContext<LessonActivityAttributes>

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                Circle().fill(LinearGradient(colors: [widgetBrand, widgetPink], startPoint: .topLeading, endPoint: .bottomTrailing))
                Text(context.attributes.targetFlag).font(.title)
            }
            .frame(width: 52, height: 52)

            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text(context.attributes.title).font(.headline).lineLimit(1)
                    Spacer()
                    Label("\(context.state.streak)", systemImage: "flame.fill").font(.subheadline.bold()).foregroundStyle(widgetFlame)
                }
                if context.state.mode == .lesson {
                    ProgressView(value: Double(context.state.completed), total: Double(max(1, context.state.total)))
                        .tint(widgetBrand)
                    HStack {
                        Text(context.state.status).font(.caption)
                        Spacer()
                        Text("+\(context.state.xp) XP").font(.caption.bold()).foregroundStyle(widgetGold)
                    }
                } else if let deadline = context.state.deadline {
                    Text(context.state.status).font(.caption)
                    HStack {
                        Text(T("Kalan süre:", "Time left:")).font(.caption2).opacity(0.8)
                        Text(timerInterval: Date()...max(deadline, Date()), countsDown: true)
                            .font(.headline.monospacedDigit())
                            .foregroundStyle(widgetFlame)
                    }
                }
            }
        }
        .foregroundStyle(.white)
        .padding(16)
    }
}
