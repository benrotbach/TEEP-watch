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

/// One exercise of a workout that goes on, on the watch.
struct Exercise: Codable, Equatable {
    struct Warm: Codable, Equatable { var w: Double; var r: Int }
    var name: String
    var weight: Double
    var reps: Int
    var sets: Int
    /// The last time: weight and reps of the first set.
    var lastWeight: Double?
    var lastReps: Int?
    /// The weight is not known yet and has to be chosen before the first set.
    var choose = false
    /// Sets that were done today.
    var done = 0
    /// 1 = held for time, and `reps` is seconds.
    var t: Int? = nil
    /// Warm-up sets, and how many of them were done.
    var warm: [Warm]? = nil
    var warmDone: Int? = nil
    /// Two exercises with the same number are done in turns.
    var group: Int? = nil
    /// The usual exercise, when this one took its place for today: other equipment. One at most.
    var usual: [Exercise]? = nil
    var timed: Bool { t == 1 }
    var isDone: Bool { done >= sets }
    /// The warm-up set that waits now. After the first real set there is none any more.
    var warmAt: Int? { let n = warmDone ?? 0; return done == 0 && n < (warm?.count ?? 0) ? n : nil }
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
        /// 1 = held for time, and `r` is seconds.
        var t: Int? = nil
        /// The warm-up sets, each one a weight and reps. They are not counted and not sent back.
        var wu: [[Double]]? = nil
        /// Two exercises with the same number are a superset.
        var g: Int? = nil

        /// Only warm-up sets that make sense. One that does not is no reason to refuse the plan.
        var warm: [Exercise.Warm] {
            guard t != 1, let wu, wu.count <= 3 else { return [] }
            return wu.compactMap { $0.count == 2 && $0[0] > 0 && $0[0] <= 500 && (1...50).contains($0[1]) ? .init(w: $0[0], r: Int($0[1])) : nil }
        }
        var fine: Bool { !n.isEmpty && n.count <= 80 && (0...500).contains(w ?? 0) && (1...(t == 1 ? 900 : 200)).contains(r) && (1...20).contains(s) }
    }
    /// A name may end with marks: * = body weight, ~ = held for time.
    struct Catalog: Codable, Equatable {
        struct Group: Codable, Equatable { var g: String; var n: [String] }
        /// Reps and sets for an exercise that was never done.
        var r: Int
        var s: Int
        var l: [Group]

        func items(_ g: Group) -> [Item] {
            g.n.map { raw in
                let marks = raw.reversed().prefix { $0 == "*" || $0 == "~" }, held = marks.contains("~")
                return Item(n: String(raw.dropLast(marks.count)), w: marks.contains("*") ? 0 : nil, r: held ? 30 : r, s: s, t: held ? 1 : nil)
            }.filter(\.fine)
        }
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

    /// A workout that can be chosen on any day, whatever the plan says.
    struct Other: Codable, Equatable, Identifiable {
        /// "A", "B" or "F" for strength, "E" for an easy run.
        var id: String
        var title: String
        var ex: [Item]
        var run: [RunStep]? = nil

        var fine: Bool {
            ["A", "B", "F", "E"].contains(id) && !title.isEmpty && title.count <= 80 && ex.count <= 40 && ex.allSatisfy(\.fine)
                && (id == "E" ? !(run ?? []).isEmpty : !ex.isEmpty && run == nil) && (run ?? []).count <= 80 && (run ?? []).allSatisfy(\.fine)
        }
    }
    /// Which of them the workout of today is, if it is one.
    var own: String? = nil
    var more: [Other]? = nil
    /// Exercises that can be added in the middle of a workout, the person's own first.
    var names: [Item]? = nil
    /// The whole list of the page, by muscle.
    var cat: Catalog? = nil
    /// The top of the first four pulse zones.
    var zones: [Int]? = nil

    /// One of the days after this one.
    struct Day: Codable, Equatable {
        var day: String
        var title: String
        var kind: String
        var ex: [Item]
        var run: [RunStep]? = nil
        var own: String? = nil
        var fine: Bool { day.count == 10 && ex.count <= 40 && ex.allSatisfy(\.fine) && (run ?? []).count <= 80 && (run ?? []).allSatisfy(\.fine) }
    }
    var next: [Day]? = nil
    /// The same exercise on other equipment, by the usual name.
    var eq: [String: [Item]]? = nil

    /// The plan as it is on this day: the watch knows its workout also when the iPhone was not opened since. Nil when the day is not known.
    func on(_ today: String) -> DayPlan? {
        if day == today { return self }
        guard let n = next?.first(where: { $0.day == today }) else { return nil }
        var p = self
        p.more = others(today: today, done: false).filter { $0.id != n.own }
        p.day = n.day; p.title = n.title; p.kind = n.kind; p.ex = n.ex; p.run = n.run; p.own = n.own
        p.done = false
        p.next = next?.filter { $0.day > today }
        return p
    }

    /// What can be chosen. The page leaves out the workout that waits today. It comes back once it is done, or when the plan is of an earlier day.
    func others(today: String, done: Bool) -> [Other] {
        var l = more ?? []
        if let own, done || day != today, !l.contains(where: { $0.id == own }) {
            let o = Other(id: own, title: own == "A" || own == "B" ? "\(own) · \(title)" : title, ex: ex, run: run)
            if o.fine { l.append(o) }
        }
        let order = ["A", "B", "F", "E"]
        return l.sorted { (order.firstIndex(of: $0.id) ?? 9) < (order.firstIndex(of: $1.id) ?? 9) }
    }

    /// Only a message that makes sense.
    static func read(_ d: Data) -> DayPlan? {
        guard d.count < 60_000, var p = try? JSONDecoder().decode(DayPlan.self, from: d), p.v == 1, p.day.count == 10,
              (10...600).contains(p.rest), p.ex.count <= 40,
              p.ex.allSatisfy(\.fine),
              (p.run ?? []).count <= 80, (p.run ?? []).allSatisfy(\.fine)
        else { return nil }
        p.more = p.more?.filter(\.fine)
        p.next = p.next.map { Array($0.filter(\.fine).prefix(7)) }
        p.eq = p.eq.map { $0.mapValues { Array($0.filter { $0.fine && $0.t != 1 }.prefix(6)) }.filter { !$0.value.isEmpty } }
        p.names = p.names.map { Array($0.filter(\.fine).prefix(80)) }
        if let c = p.cat, !(1...200).contains(c.r) || !(1...20).contains(c.s) || c.l.count > 20 { p.cat = nil }
        if let z = p.zones, z.count != 4 || z != z.sorted() || !z.allSatisfy({ (60...230).contains($0) }) { p.zones = nil }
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
        /// 1 = `r` is seconds, 0 = reps. No word = a watch app from before this was known.
        var t: Int? = nil
        /// The usual exercise, when this one took its place for today.
        var f: String? = nil
    }
    /// Only for the file that goes to Strava. The TEEP page does not get it.
    struct Detail: Codable, Equatable {
        /// Seconds since 1970, and the length of the workout in seconds.
        var start: Double
        var secs: Int
        var title: String? = nil
        var cal: Int? = nil
        /// The pulse: seconds from the start, and the beats.
        var at: [Int]? = nil
        var hr: [Int]? = nil
    }
    var v = 1
    var id: String
    var day: String
    var sets: [Done]
    /// Reps left in the tank for each exercise: 0, 1 (one or two), 3 (three or more).
    var eff: [String: Int]
    /// "A", "B" or "F" when it was chosen on top of the plan of the day.
    var extra: String? = nil
    var run: RunResult? = nil
    var detail: Detail? = nil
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
