import Foundation

/// Today, as the TEEP page tells it. The phone passes it on to the watch.
struct DayPlan: Codable, Equatable {
    struct Item: Codable, Equatable {
        var n: String
        /// Kilograms, 0 = body weight, nil = the weight is still to be chosen.
        var w: Double?
        var r: Int
        var s: Int
        /// The last time.
        var lw: Double?
        var lr: Int?
    }
    var v: Int
    var day: String
    var title: String
    /// "strength", "rest" or "other".
    var kind: String
    var done: Bool
    var rest: Double
    var ex: [Item]

    /// Only a message that makes sense.
    static func read(_ d: Data) -> DayPlan? {
        guard d.count < 60_000, let p = try? JSONDecoder().decode(DayPlan.self, from: d), p.v == 1, p.day.count == 10,
              (10...600).contains(p.rest), p.ex.count <= 40,
              p.ex.allSatisfy({ !$0.n.isEmpty && $0.n.count <= 80 && (0...500).contains($0.w ?? 0) && (1...200).contains($0.r) && (1...20).contains($0.s) })
        else { return nil }
        return p
    }
}

/// A workout that was done on the watch, on its way to the TEEP page.
struct WorkoutResult: Codable, Equatable {
    struct Done: Codable, Equatable {
        var n: String
        var w: Double
        var r: Int
    }
    var v = 1
    var id: String
    var day: String
    var sets: [Done]
    /// Reps left in the tank for each exercise: 0, 1 (one or two), 3 (three or more).
    var eff: [String: Int]
}

/// The date the way TEEP writes it, by the clock of this device.
func dayText(_ d: Date, _ calendar: Calendar = .current) -> String {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = calendar.timeZone
    let p = c.dateComponents([.year, .month, .day], from: d)
    return String(format: "%04d-%02d-%02d", p.year ?? 0, p.month ?? 0, p.day ?? 0)
}

/// Messages that wait on the device until the other side has them.
struct Outbox {
    let key: String
    var store = UserDefaults.standard
    var all: [Data] { store.array(forKey: key) as? [Data] ?? [] }
    func add(_ d: Data) { if !all.contains(d) { store.set(Array((all + [d]).suffix(50)), forKey: key) } }
    func remove(_ d: Data) { store.set(all.filter { $0 != d }, forKey: key) }
}
