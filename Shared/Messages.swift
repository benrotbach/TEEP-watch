import Foundation

/// One step of a run: by time (seconds) or by distance (meters).
struct RunStep: Codable, Equatable {
    var n: String
    var t: Double? = nil
    var m: Double? = nil
    /// The range of the pace, in seconds for a kilometer: the fast end and the slow end.
    var lo: Double? = nil
    var hi: Double? = nil
    /// The highest pulse.
    var hr: Int? = nil
    /// Which one of how many, inside a block of repeats.
    var i: Int? = nil
    var of: Int? = nil

    var fine: Bool {
        guard !n.isEmpty, n.count <= 40, (t == nil) != (m == nil), (lo == nil) == (hi == nil) else { return false }
        if let t, !(5...14_400).contains(t) { return false }
        if let m, !(20...60_000).contains(m) { return false }
        if let lo, let hi, !(120...1200).contains(lo) || !(120...1200).contains(hi) || lo > hi { return false }
        if let hr, !(60...230).contains(hr) { return false }
        return true
    }
}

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
    /// "strength", "run", "rest" or "other".
    var kind: String
    var done: Bool
    var rest: Double
    var ex: [Item]
    /// The steps, when today is a run.
    var run: [RunStep]? = nil

    /// Only a message that makes sense.
    static func read(_ d: Data) -> DayPlan? {
        guard d.count < 60_000, let p = try? JSONDecoder().decode(DayPlan.self, from: d), p.v == 1, p.day.count == 10,
              (10...600).contains(p.rest), p.ex.count <= 40,
              p.ex.allSatisfy({ !$0.n.isEmpty && $0.n.count <= 80 && (0...500).contains($0.w ?? 0) && (1...200).contains($0.r) && (1...20).contains($0.s) }),
              (p.run ?? []).count <= 80, (p.run ?? []).allSatisfy(\.fine)
        else { return nil }
        return p
    }
}

/// A run that was done: meters, seconds, pulse, and each step on its own.
struct RunResult: Codable, Equatable {
    struct Lap: Codable, Equatable {
        var n: String
        var m: Double
        var t: Double
    }
    var m: Double
    var t: Double
    var hr: Int?
    var top: Int?
    var laps: [Lap]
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
    var run: RunResult? = nil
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
