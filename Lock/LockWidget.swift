import SwiftUI
import WidgetKit

@main
struct TeepLock: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: LockKind.self) { c in
            LockCard(started: c.attributes.started, s: c.state)
                .activityBackgroundTint(LockCard.ink)
                .activitySystemActionForegroundColor(LockCard.lime)
        } dynamicIsland: { c in
            DynamicIsland {
                DynamicIslandExpandedRegion(.bottom) { LockCard(started: c.attributes.started, s: c.state) }
            } compactLeading: {
                if c.state.pulse > 0 {
                    HStack(spacing: 3) { Image(systemName: "heart.fill"); Text(String(c.state.pulse)).monospacedDigit() }.foregroundStyle(LockCard.zoneColor(c.state.zone))
                } else {
                    Image(systemName: "dumbbell.fill").foregroundStyle(LockCard.lime)
                }
            } compactTrailing: {
                if c.state.mode == .over { Image(systemName: "checkmark") } else { LockClock(started: c.attributes.started, s: c.state).frame(maxWidth: 48) }
            } minimal: {
                Image(systemName: "dumbbell.fill").foregroundStyle(LockCard.lime)
            }
        }
    }
}
