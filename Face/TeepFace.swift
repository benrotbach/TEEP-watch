import SwiftUI
import WidgetKit

struct FaceEntry: TimelineEntry { let date: Date; let plan: DayPlan? }

struct FaceTimes: TimelineProvider {
    static let example = DayPlan(v: 1, day: "2026-01-01", title: "אימון כוח", kind: "strength", done: false, rest: 90, ex: [.init(n: "סקוואט", w: 40, r: 8, s: 3)])
    func placeholder(in _: Context) -> FaceEntry { FaceEntry(date: .now, plan: FaceTimes.example) }
    func getSnapshot(in c: Context, completion: @escaping (FaceEntry) -> Void) {
        completion(FaceEntry(date: .now, plan: c.isPreview ? FaceTimes.example : Today.read(on: .now)))
    }
    /// Now, and an empty face from midnight until the phone tells about the new day.
    func getTimeline(in _: Context, completion: @escaping (Timeline<FaceEntry>) -> Void) {
        let now = Date(), night = Calendar.current.startOfDay(for: now.addingTimeInterval(26 * 3600))
        let next = Calendar.current.isDate(night, inSameDayAs: now) ? now.addingTimeInterval(24 * 3600) : night
        completion(Timeline(entries: [FaceEntry(date: now, plan: Today.read(on: now)), FaceEntry(date: next, plan: Today.read(on: next))], policy: .atEnd))
    }
}

struct FaceView: View {
    @Environment(\.widgetFamily) private var family
    let entry: FaceEntry
    var body: some View {
        Group {
            switch family {
            case .accessoryRectangular: FaceWide(plan: entry.plan)
            case .accessoryInline: Text(entry.plan?.title ?? "TEEP")
            case .accessoryCorner: FaceRound(plan: entry.plan).widgetLabel(entry.plan?.title ?? "TEEP")
            default: ZStack { AccessoryWidgetBackground(); FaceRound(plan: entry.plan) }
            }
        }
        .containerBackground(.clear, for: .widget)
    }
}

@main
struct TeepFace: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "today", provider: FaceTimes()) { FaceView(entry: $0) }
            .configurationDisplayName("האימון של היום")
            .description("מה יש היום ב־TEEP")
            .supportedFamilies([.accessoryRectangular, .accessoryCircular, .accessoryCorner, .accessoryInline])
    }
}
