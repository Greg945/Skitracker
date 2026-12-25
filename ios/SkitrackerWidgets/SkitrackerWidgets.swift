import ActivityKit
import SwiftUI
import WidgetKit

@main
struct SkitrackerWidgets: WidgetBundle {
    var body: some Widget { SkiDayLiveActivity() }
}

struct SkiDayLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: SkiDayActivity.self) { context in
            LockScreenView(state: context.state, isStale: context.isStale)
                .activityBackgroundTint(.white)
                .activitySystemActionForegroundColor(Ink.navy)
        } dynamicIsland: { context in
            // Das iPhone 14 hat keine Dynamic Island; für die iPhones der Freunde.
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Speed(value: context.state.speed, size: 34, color: .white, unit: .white.opacity(0.7))
                }
                DynamicIslandExpandedRegion(.trailing) {
                    VStack(alignment: .trailing, spacing: 0) {
                        Text("Höchsttempo").font(.caption2.weight(.semibold)).foregroundStyle(.white.opacity(0.7))
                        Text("\(context.state.maxSpeed)").font(.title3.weight(.heavy).width(.expanded)).foregroundStyle(Ink.mint)
                    }
                    .monospacedDigit()
                }
                DynamicIslandExpandedRegion(.bottom) {
                    if let rating = context.state.rating { RatingStars(rating: rating, outline: .white) }
                }
            } compactLeading: {
                Image(systemName: context.state.activity.systemImage).foregroundStyle(Ink.mint)
            } compactTrailing: {
                Text("\(context.state.speed)").monospacedDigit().font(.caption.weight(.heavy))
            } minimal: {
                Text("\(context.state.speed)").monospacedDigit().font(.caption2.weight(.heavy))
            }
        }
    }
}

#Preview("Sperrbildschirm", as: .content, using: SkiDayActivity(start: .now)) {
    SkiDayLiveActivity()
} contentStates: {
    SkiDayActivity.ContentState(speed: 47, maxSpeed: 83, activity: .run)
    SkiDayActivity.ContentState(speed: 0, maxSpeed: 83, activity: .pause)
    SkiDayActivity.ContentState(speed: 18, maxSpeed: 83, activity: .lift, rating: .init(piste: "piste:13", number: "13", color: .red))
}
