import Foundation

/// What the watch app and the watch face both know: today's plan, in a place that both can read.
enum Today {
    static let group = "group.com.teepapp.app"
    static var store: UserDefaults { UserDefaults(suiteName: group) ?? .standard }

    static func write(_ p: DayPlan?) { store.set(p.flatMap { try? JSONEncoder().encode($0) }, forKey: "today") }
    /// Only a plan of this very day. Yesterday's workout is never shown as today's.
    static func read(on d: Date, _ calendar: Calendar = .current, from s: UserDefaults? = nil) -> DayPlan? {
        guard let data = (s ?? store).data(forKey: "today"), let p = DayPlan.read(data), p.day == dayText(d, calendar) else { return nil }
        return p
    }
}

func metersText(_ m: Double) -> String {
    if m < 1000 { return "\(Int(m.rounded())) מ׳" }
    let k = (m / 10).rounded(.down) / 100
    return (k == k.rounded() ? String(Int(k)) : String(format: k * 10 == (k * 10).rounded() ? "%.1f" : "%.2f", k)) + " ק״מ"
}

func runLine(_ l: [RunStep]) -> String {
    if let r = l.first(where: { $0.i != nil && $0.m != nil }), let m = r.m, let n = r.of { return "\(n) חזרות של \(metersText(m))" }
    if let m = l.max(by: { ($0.m ?? 0) < ($1.m ?? 0) })?.m { return metersText(m) }
    return "\(l.count) שלבים"
}

/// One short line under a workout that can be chosen.
func otherLine(_ o: DayPlan.Other) -> String {
    if let r = o.run { return runLine(r) }
    let sets = o.ex.reduce(0) { $0 + $1.s }
    return (o.ex.count == 1 ? "תרגיל אחד" : "\(o.ex.count) תרגילים") + " · " + (sets == 1 ? "סט אחד" : "\(sets) סטים")
}

/// One short line under the name of the workout.
func planLine(_ p: DayPlan) -> String {
    if p.done { return "כבר בוצע היום" }
    if p.kind == "run", let r = p.run, !r.isEmpty { return runLine(r) }
    if !p.ex.isEmpty { return "\(p.ex.count) תרגילים · \(p.ex.reduce(0) { $0 + $1.s }) סטים" }
    return p.kind == "rest" ? "היום נחים" : "האימון הזה עוד לא בשעון"
}
