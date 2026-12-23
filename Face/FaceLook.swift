import SwiftUI

/// The big look on the watch face: the name of today's workout and one line about it.
struct FaceWide: View {
    let plan: DayPlan?
    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(plan == nil ? "TEEP" : "היום").font(.system(size: 13, weight: .semibold)).opacity(0.75)
            Text(plan?.title ?? "עוד אין אימון").font(.system(size: 19, weight: .heavy)).lineLimit(1).minimumScaleFactor(0.65)
            Text(plan.map(planLine) ?? "פותחים את TEEP באייפון").font(.system(size: 14)).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .environment(\.layoutDirection, .rightToLeft)
    }
}

/// The small round look: a sign for the kind of day.
struct FaceRound: View {
    let plan: DayPlan?
    static func sign(_ p: DayPlan?) -> String {
        guard let p else { return "iphone" }
        if p.done { return "checkmark" }
        switch p.kind {
        case "strength": return "dumbbell.fill"
        case "run": return "figure.run"
        case "rest": return "bed.double.fill"
        default: return "figure.martial.arts"
        }
    }
    var body: some View {
        Image(systemName: FaceRound.sign(plan)).font(.system(size: 20, weight: .heavy))
            .accessibilityLabel(plan.map { "\($0.title), \(planLine($0))" } ?? "עוד אין אימון")
    }
}
