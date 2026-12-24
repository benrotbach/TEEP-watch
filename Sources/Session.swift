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
    /// Sets that were done today.
    var done = 0
    var isDone: Bool { done >= sets }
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
    /// The exercise on the screen. Past the end when the workout is over.
    var index = 0
    /// The exercise of the last set that was done.
    var lastAt: Int?
    var setsDone: Int { exercise?.done ?? 0 }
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
        // The exercises may have been mixed. TEEP gets each one in one piece, in the order they were started.
        var names: [String] = []
        for l in logs where !names.contains(l.name) { names.append(l.name) }
        let sets = names.flatMap { n in logs.filter { $0.name == n } }
        return WorkoutResult(id: id, day: day, sets: sets.map { .init(n: $0.name, w: $0.weight, r: $0.reps) }, eff: effort.mapValues(\.rawValue), extra: extra)
    }

    var finished: Bool { index >= plan.count }
    var exercise: Exercise? { finished ? nil : plan[index] }
    /// The exercise that was just finished and not asked about yet.
    var asking: String? {
        guard let i = lastAt, finished || plan[i].isDone else { return nil }
        let name = plan[i].name
        return effort[name] == nil && !skippedAsk.contains(name) ? name : nil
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
        restUntil = nil
    }

    mutating func finishSet(now: Date) {
        guard let e = exercise, restUntil == nil, !choosing else { return }
        logs.append(SetLog(name: e.name, weight: weight, reps: reps, at: now))
        keepPlace()
        lastAt = index
        plan[index].done += 1
        if plan[index].isDone { nextExercise() }
        if !finished {
            restLength = rest
            restUntil = now.addingTimeInterval(restLength)
        }
    }

    /// An exercise that is left in the middle keeps its weight and reps for later.
    private mutating func keepPlace() {
        guard !finished else { return }
        plan[index].weight = weight
        plan[index].reps = reps
        plan[index].choose = choosing
    }

    private mutating func open(_ i: Int) {
        index = i
        guard let e = exercise else { return }
        weight = e.weight
        reps = e.reps
        choosing = e.choose
    }

    /// The next one that has sets left, down the list and then from its top.
    private mutating func nextExercise() {
        let order = Array(plan.indices.dropFirst(index + 1)) + Array(plan.indices.prefix(index + 1))
        open(order.first { !plan[$0].isDone } ?? plan.count)
    }

    /// Any exercise that has sets left can be the one now. During a rest it is the one after it.
    func canGo(_ i: Int) -> Bool { begun && !finished && plan.indices.contains(i) && !plan[i].isDone }
    mutating func go(_ i: Int) {
        guard canGo(i), i != index else { return }
        keepPlace()
        open(i)
    }

    /// In the rest after the last set of an exercise, "one more set" still means that exercise.
    private var justDone: Bool {
        guard restUntil != nil, let i = lastAt, i != index else { return false }
        return plan[i].isDone
    }
    /// The exercise that one more set or one set less is about.
    var changing: Exercise? { finished ? nil : justDone ? plan[lastAt!] : plan[index] }

    mutating func addSet() {
        guard begun, !finished else { return }
        if justDone, let i = lastAt, let last = logs.last {
            keepPlace()
            open(i)
            weight = last.weight
            reps = last.reps
            choosing = false
            // it is asked again after the set that was added
            effort[last.name] = nil
            skippedAsk.remove(last.name)
        }
        plan[index].sets += 1
    }

    /// Only a set that was not done yet can be taken off, and never the only one.
    var canDropSet: Bool { begun && !finished && !justDone && plan[index].sets > 1 }
    mutating func dropSet() {
        guard canDropSet else { return }
        plan[index].sets -= 1
        guard plan[index].isDone else { return }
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

    static let ladder = Ladder.all
    static func rung(_ w: Double) -> Int { Ladder.rung(w) }

    /// An invented workout.
    static let sample = [
        Exercise(name: "לחיצת חזה במכונה", weight: 60, reps: 10, sets: 3, lastWeight: 57.5, lastReps: 12),
        Exercise(name: "חתירה בכבל בישיבה", weight: 50, reps: 10, sets: 3, lastWeight: 50, lastReps: 9),
        Exercise(name: "לחיצת כתפיים במכונה", weight: 30, reps: 10, sets: 3, lastWeight: 30, lastReps: 9),
        Exercise(name: "פשיטת מרפקים בכבל", weight: 20, reps: 12, sets: 3),
    ]
}

// MARK: the same workout on the iPhone

extension Session {
    /// Changes with every set, every rest and every move, so a press that comes late is not counted twice.
    var step: String { "\(logs.count).\(index).\(restUntil == nil ? 0 : 1)" }

    func live(now: Date, pulse: Int) -> Live {
        Live(id: id, at: now, step: step, started: started,
             ex: plan.map { .init(n: $0.name, d: $0.done, s: $0.sets, w: $0.choose ? nil : $0.weight) },
             index: index, weight: weight, reps: reps, choosing: choosing,
             rest: restUntil, length: restLength, ask: asking,
             did: finished ? [] : logs.filter { $0.name == plan[index].name }.map { .init(w: $0.weight, r: $0.reps) },
             fresh: lastAt != index, sets: logs.count, pulse: pulse)
    }

    /// Does what was pressed on the iPhone. False when it was about a moment that has passed.
    mutating func obey(_ c: LiveCommand, now: Date) -> Bool {
        guard c.id == id, c.step == step, begun else { return false }
        switch c.act {
        case .look: return false
        case .effort:
            guard asking != nil, let v = c.value, let e = Effort(rawValue: v) else { return false }
            answer(e)
            return true
        default: break
        }
        guard !finished else { return false }
        if let w = c.weight, (0...500).contains(w), c.act == .numbers || c.act == .done { weight = w; choosing = false }
        if let r = c.reps, (1...200).contains(r), c.act == .numbers || c.act == .done { reps = r }
        switch c.act {
        case .numbers: return true
        case .done:
            guard restUntil == nil, !choosing else { return false }
            finishSet(now: now)
        case .pick:
            guard let i = c.value, canGo(i) else { return false }
            go(i)
        case .more:
            guard restUntil != nil else { return false }
            addRest(30, now: now)
        case .skip:
            guard restUntil != nil else { return false }
            endRest()
        case .look, .effort: break
        }
        return true
    }
}
