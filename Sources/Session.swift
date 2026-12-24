import Foundation

struct Exercise: Codable, Equatable {
    var name: String
    var weight: Double
    var reps: Int
    var sets: Int
    /// The last time: weight and reps of the first set.
    var lastWeight: Double?
    var lastReps: Int?
    /// The weight is not known yet and has to be chosen before the first set.
    var choose = false
}

/// How many reps were left in the tank, with the same values as TEEP: 0, 1 (one or two), 3 (three or more).
enum Effort: Int, Codable, CaseIterable { case none = 0, few = 1, many = 3 }

struct SetLog: Codable, Equatable {
    var name: String
    var weight: Double
    var reps: Int
    var at: Date
}

/// One workout: what is planned, what was done and where we are. No screen code, so it is tested on its own.
struct Session: Codable, Equatable {
    var id = UUID().uuidString
    /// The day in TEEP that this workout belongs to.
    var day = ""
    /// "A", "B" or "F" when it was chosen on top of the plan of the day.
    var extra: String?
    /// Already on its way to the phone.
    var sent = false
    var rest: TimeInterval = 90

    var plan: [Exercise]
    var logs: [SetLog] = []
    var started: Date
    var begun = false
    var index = 0
    var setsDone = 0
    var weight: Double
    var reps: Int
    var effort: [String: Effort] = [:]
    var restUntil: Date?
    var restLength: TimeInterval = 90
    var choosing = false

    init(plan: [Exercise], started: Date) {
        self.plan = plan
        self.started = started
        weight = plan.first?.weight ?? 0
        reps = plan.first?.reps ?? 0
        choosing = plan.first?.choose ?? false
    }

    init(_ p: DayPlan, started: Date) {
        self.init(items: p.ex, day: p.day, rest: p.rest, started: started)
    }

    /// A workout that was chosen from the list.
    init(_ o: DayPlan.Other, day: String, rest: TimeInterval, started: Date) {
        self.init(items: o.ex, day: day, rest: rest, started: started)
        extra = o.id
    }

    private init(items: [DayPlan.Item], day: String, rest: TimeInterval, started: Date) {
        self.init(plan: items.map { Exercise(name: $0.n, weight: $0.w ?? 0, reps: $0.r, sets: $0.s, lastWeight: $0.lw, lastReps: $0.lr, choose: $0.w == nil) }, started: started)
        self.day = day
        self.rest = rest
        restLength = rest
    }

    /// What goes back to TEEP. Nothing when no set was done.
    var result: WorkoutResult? {
        guard !logs.isEmpty, !day.isEmpty else { return nil }
        return WorkoutResult(id: id, day: day, sets: logs.map { .init(n: $0.name, w: $0.weight, r: $0.reps) }, eff: effort.mapValues(\.rawValue), extra: extra)
    }

    var finished: Bool { index >= plan.count }
    var exercise: Exercise? { finished ? nil : plan[index] }
    /// The exercise that was just finished and not asked about yet.
    var asking: String? {
        guard setsDone == 0, index > 0, let name = logs.last?.name, effort[name] == nil, !skippedAsk.contains(name) else { return nil }
        return name
    }
    var skippedAsk: Set<String> = []
    mutating func answer(_ e: Effort?) {
        guard let name = asking else { return }
        if let e { effort[name] = e } else { skippedAsk.insert(name) }
    }

    var totalSets: Int { plan.reduce(0) { $0 + $1.sets } }
    var minutes: Int {
        guard let last = logs.last?.at else { return 0 }
        return max(1, Int((last.timeIntervalSince(started) / 60).rounded()))
    }

    mutating func begin(now: Date) {
        guard !begun else { return }
        begun = true
        started = now
    }

    /// Ends the workout before all the sets are done. What was done stays.
    mutating func endNow() {
        index = plan.count
        setsDone = 0
        restUntil = nil
    }

    mutating func finishSet(now: Date) {
        guard let e = exercise, restUntil == nil, !choosing else { return }
        logs.append(SetLog(name: e.name, weight: weight, reps: reps, at: now))
        setsDone += 1
        if setsDone >= e.sets { nextExercise() }
        if !finished {
            restLength = rest
            restUntil = now.addingTimeInterval(restLength)
        }
    }

    private mutating func nextExercise() {
        index += 1
        setsDone = 0
        if let next = exercise {
            weight = next.weight
            reps = next.reps
            choosing = next.choose
        }
    }

    /// In the rest after the last set of an exercise, "one more set" still means that exercise.
    private var justDone: Bool { restUntil != nil && setsDone == 0 && index > 0 }
    /// The exercise that one more set or one set less is about.
    var changing: Exercise? { finished ? nil : justDone ? plan[index - 1] : plan[index] }

    mutating func addSet() {
        guard begun, !finished else { return }
        if justDone, let last = logs.last {
            index -= 1
            setsDone = plan[index].sets
            weight = last.weight
            reps = last.reps
            choosing = false
            // it is asked again after the set that was added
            effort[last.name] = nil
            skippedAsk.remove(last.name)
        }
        plan[index].sets += 1
    }

    /// The exercise that "skip" is about: the one on the screen, or the next one during the rest. Not when nothing else is left.
    var skippable: Exercise? { begun && index < plan.count - 1 ? plan[index] : nil }
    /// Goes on to the next exercise. What is left of this one waits at the end of the workout.
    mutating func skipExercise() {
        guard var rest = skippable else { return }
        if setsDone == 0 {
            plan.append(plan.remove(at: index))
            index -= 1
        } else {
            rest.sets -= setsDone
            rest.weight = weight
            rest.reps = reps
            plan[index].sets = setsDone
            plan.append(rest)
        }
        nextExercise()
    }

    /// Only a set that was not done yet can be taken off, and never the only one.
    var canDropSet: Bool { begun && !finished && !justDone && plan[index].sets > 1 }
    mutating func dropSet() {
        guard canDropSet else { return }
        plan[index].sets -= 1
        guard setsDone >= plan[index].sets else { return }
        nextExercise()
        if finished { restUntil = nil }
    }

    mutating func addRest(_ seconds: TimeInterval, now: Date) {
        guard let end = restUntil else { return }
        restUntil = max(end, now).addingTimeInterval(seconds)
        restLength += seconds
    }

    mutating func endRest() { restUntil = nil }

    func restLeft(now: Date) -> TimeInterval { max(0, restUntil?.timeIntervalSince(now) ?? 0) }
    func restShare(now: Date) -> Double { restLength > 0 ? min(1, restLeft(now: now) / restLength) : 0 }

    /// The weights TEEP uses: 0 (body weight), 2 to 10 in steps of 2, then steps of 2.5.
    static let ladder: [Double] = [0, 2, 4, 6, 8, 10] + stride(from: 12.5, through: 300, by: 2.5)
    static func rung(_ w: Double) -> Int {
        ladder.indices.min { abs(ladder[$0] - w) < abs(ladder[$1] - w) } ?? 0
    }

    /// An invented workout.
    static let sample = [
        Exercise(name: "לחיצת חזה במכונה", weight: 60, reps: 10, sets: 3, lastWeight: 57.5, lastReps: 12),
        Exercise(name: "חתירה בכבל בישיבה", weight: 50, reps: 10, sets: 3, lastWeight: 50, lastReps: 9),
        Exercise(name: "לחיצת כתפיים במכונה", weight: 30, reps: 10, sets: 3, lastWeight: 30, lastReps: 9),
        Exercise(name: "פשיטת מרפקים בכבל", weight: 20, reps: 12, sets: 3),
    ]
}

func clockText(_ seconds: TimeInterval) -> String {
    let s = Int(seconds.rounded(.up))
    return String(format: "%d:%02d", s / 60, s % 60)
}

func weightText(_ w: Double) -> String {
    w == w.rounded() ? String(Int(w)) : String(format: "%.1f", w)
}
