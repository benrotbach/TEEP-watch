import Foundation

/// How many reps were left in the tank, with the same values as TEEP: 0, 1 (one or two), 3 (three or more).
enum Effort: Int, Codable, CaseIterable { case none = 0, few = 1, many = 3 }

struct SetLog: Codable, Equatable {
    var name: String
    var weight: Double
    var reps: Int
    var at: Date
    var t: Int? = nil
    /// The usual exercise, when this one took its place for today.
    var f: String? = nil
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
    /// When a superset went straight on to its other exercise.
    var jumped: Date?
    /// The rest that runs now is a short one, after a warm-up set.
    var short: Bool?
    /// Since when the exercise is held. A few seconds ahead at first, to get into place.
    var holdFrom: Date?
    var title: String?
    /// The exercises on other equipment, by the usual name, and how many times one was changed.
    var eq: [String: [DayPlan.Item]]?
    var swaps: Int?
    static let ready: TimeInterval = 5
    static let warmRest: TimeInterval = 45

    init(plan: [Exercise], started: Date) {
        self.plan = plan
        self.started = started
        weight = 0
        reps = 0
        open(plan.isEmpty ? 0 : lead(0))
    }

    init(_ p: DayPlan, started: Date) {
        self.init(items: p.ex, day: p.day, rest: p.rest, started: started)
        title = p.title
        eq = p.eq
    }

    /// A workout that was chosen from the list.
    init(_ o: DayPlan.Other, day: String, rest: TimeInterval, started: Date, eq: [String: [DayPlan.Item]]? = nil) {
        self.init(items: o.ex, day: day, rest: rest, started: started)
        extra = o.id
        title = o.title
        self.eq = eq
    }

    private init(items: [DayPlan.Item], day: String, rest: TimeInterval, started: Date) {
        self.init(plan: items.map { Exercise(name: $0.n, weight: $0.w ?? 0, reps: $0.r, sets: $0.s, lastWeight: $0.lw, lastReps: $0.lr, choose: $0.w == nil, t: $0.t, warm: $0.warm.isEmpty ? nil : $0.warm, group: $0.g) }, started: started)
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
        return WorkoutResult(id: id, day: day, sets: sets.map { .init(n: $0.name, w: $0.weight, r: $0.reps, t: $0.t ?? 0, f: $0.f) }, eff: effort.mapValues(\.rawValue), extra: extra)
    }

    var finished: Bool { index >= plan.count }
    var exercise: Exercise? { finished ? nil : plan[index] }
    /// The exercise that was just finished and not asked about yet.
    var asking: String? {
        guard let i = lastAt else { return nil }
        // straight on to the other exercise of a superset: the questions wait for the rest
        if !finished, restUntil == nil, i != index, mates(i).contains(index) { return nil }
        // after a superset both are asked about, one after the other
        let both = [i] + mates(i)
        return both.first { ($0 == i && finished) || plan[$0].isDone && (finished || restUntil != nil || $0 == i) ? open(question: plan[$0].name) : false }.map { plan[$0].name }
    }
    private func open(question name: String) -> Bool { effort[name] == nil && !skippedAsk.contains(name) && logs.contains { $0.name == name } }
    var askingTimed: Bool { asking.map { a in plan.contains { $0.name == a && $0.timed } } ?? false }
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
        holdFrom = nil
    }

    /// `held` = how long it really was, when it was stopped before the goal. The goal stays for the next set.
    mutating func finishSet(now: Date, held: Int? = nil) {
        guard let e = exercise, restUntil == nil, !choosing else { return }
        // the button of the next exercise of a superset is in the same place, so a double press does not count
        if let j = jumped, now.timeIntervalSince(j) < 1, now >= j { return }
        holdFrom = nil
        jumped = nil
        short = nil
        if let n = e.warmAt { finishWarm(n, now: now); return }
        logs.append(SetLog(name: e.name, weight: weight, reps: held ?? reps, at: now, t: e.t, f: e.usual?.first?.name))
        keepPlace()
        lastAt = index
        plan[index].done += 1
        let turn = nextTurn(index)
        if let turn {
            if turn.i != index { open(turn.i) }
            if turn.now { jumped = now; return }
        } else if plan[index].isDone { nextExercise() }
        if !finished {
            restLength = rest
            restUntil = now.addingTimeInterval(restLength)
        }
    }

    // MARK: warm-up sets

    /// Nothing is logged. A short rest, and then the next warm-up set or the first real one.
    private mutating func finishWarm(_ n: Int, now: Date) {
        keepPlace()
        lastAt = index
        plan[index].warmDone = n + 1
        open(lead(first(index)))
        restLength = min(rest, Session.warmRest)
        short = true
        restUntil = now.addingTimeInterval(restLength)
    }

    var warming: Bool { exercise?.warmAt != nil }
    /// How many warm-up sets were done, over the whole workout.
    private var warmed: Int { plan.reduce(0) { $0 + ($1.warmDone ?? 0) } }

    mutating func skipWarm() {
        guard begun, warming else { return }
        holdFrom = nil
        plan[index].warmDone = plan[index].warm?.count ?? 0
        open(lead(first(index)))
    }

    // MARK: supersets

    /// The other exercises of the same superset.
    private func mates(_ i: Int) -> [Int] { plan[i].group == nil ? [] : plan.indices.filter { $0 != i && plan[$0].group == plan[i].group } }
    /// The first exercise of the superset that has sets left.
    private func first(_ i: Int) -> Int { ([i] + mates(i)).sorted().first { !plan[$0].isDone } ?? i }
    /// The warm-ups of both exercises come before the first round.
    private func lead(_ i: Int) -> Int {
        let all = ([i] + mates(i)).sorted()
        guard all.count > 1, all.allSatisfy({ plan[$0].done == 0 }) else { return i }
        return all.first { plan[$0].warmAt != nil } ?? i
    }

    /// After a set of a superset: which exercise comes, and whether at once, with no rest. Nil when the superset is over, or was none.
    private func nextTurn(_ i: Int) -> (i: Int, now: Bool)? {
        let open = ([i] + mates(i)).sorted().filter { !plan[$0].isDone }
        guard plan[i].group != nil, let least = open.min(by: { (plan[$0].done, $0) < (plan[$1].done, $1) }) else { return nil }
        return (least, plan[least].done < plan[i].done)
    }

    /// Where the exercise on the screen is in its superset. `then` = what comes right after it, with no rest. Nil for an ordinary set.
    var pair: (at: Int, then: String?)? {
        guard !finished, !warming, let o = mates(index).first else { return nil }
        let mine = plan[index].done, other = plan[o]
        if other.isDone { return other.done == mine + 1 ? (2, nil) : nil }
        return other.done <= mine ? (1, other.name) : (2, nil)
    }
    var restName: String { short == true ? "מנוחה קצרה" : "מנוחה" }
    /// Both exercises of the round that comes, each with its weight.
    var round: [String]? {
        guard let p = pair, p.then != nil, let o = mates(index).first else { return nil }
        let load = { (w: Double) in w == 0 ? "משקל גוף" : weightText(w) + " ק״ג" }
        return [plan[index].name + " · " + (choosing ? "בוחרים משקל" : load(weight)), plan[o].name + " · " + (plan[o].choose ? "בוחרים משקל" : load(plan[o].weight))]
    }
    var paired: Bool { !finished && !mates(index).isEmpty }

    /// Each one on its own from now on, for example when a machine is taken.
    mutating func split() {
        guard paired else { return }
        for i in mates(index) + [index] { plan[i].group = nil }
    }

    // MARK: other equipment

    /// The exercise on the screen on other equipment, the usual one first when it was changed. What is already in the workout is left out.
    var others: [DayPlan.Item] {
        guard begun, let e = exercise, holdFrom == nil else { return [] }
        let usual = e.usual?.first
        let back = usual.map { [DayPlan.Item(n: $0.name, w: $0.choose ? nil : $0.weight, r: $0.reps, s: e.sets)] } ?? []
        return back + (eq?[usual?.name ?? e.name] ?? []).filter { x in x.n != usual?.name && !plan.contains { $0.name == x.n } }
    }

    /// For the sets that are left, today only. The place in the workout and the sets that were done stay as they are.
    mutating func swap(_ name: String) {
        guard let x = others.first(where: { $0.n == name }) else { return }
        keepPlace()
        let e = plan[index]
        var new: Exercise
        if let u = e.usual?.first, u.name == name { new = u } else {
            new = Exercise(name: x.n, weight: x.w ?? 0, reps: x.r, sets: e.sets, lastWeight: x.lw, lastReps: x.lr, choose: x.w == nil, warm: x.warm.isEmpty ? nil : x.warm)
            var u = e.usual?.first ?? e
            u.usual = nil
            new.usual = [u]
        }
        new.sets = e.sets
        new.done = e.done
        new.group = e.group
        // it was already used today: the same weight again
        if let l = logs.last(where: { $0.name == name }) { new.weight = l.weight; new.reps = l.reps; new.choose = false }
        effort[name] = nil
        skippedAsk.remove(name)
        plan[index] = new
        swaps = (swaps ?? 0) + 1
        open(index)
    }

    /// The set before was of another exercise, or on other equipment.
    var fresh: Bool { lastAt != index || (setsDone > 0 && logs.last?.name != exercise?.name) }

    // MARK: an exercise that is held for time

    mutating func startHold(now: Date) {
        guard begun, let e = exercise, e.timed, restUntil == nil, !choosing, holdFrom == nil else { return }
        holdFrom = now.addingTimeInterval(Session.ready)
    }

    /// Stopped by a press: what was held is logged. Before the count began there is nothing to log.
    mutating func stopHold(now: Date) {
        guard let from = holdFrom else { return }
        let held = Int(now.timeIntervalSince(from) + 0.5)
        if held < 1 { holdFrom = nil } else { finishSet(now: now, held: min(held, reps)) }
    }

    mutating func cancelHold() { holdFrom = nil }

    /// The goal was reached.
    mutating func holdOver(now: Date) {
        guard let from = holdFrom else { return }
        finishSet(now: min(now, from.addingTimeInterval(Double(reps))))
        if restUntil != nil { restUntil = max(restUntil!, now) }
    }

    /// An exercise that is left in the middle keeps its weight and reps for later.
    private mutating func keepPlace() {
        guard !finished else { return }
        if let n = plan[index].warmAt { plan[index].warm?[n] = .init(w: weight, r: reps); return }
        plan[index].weight = weight
        plan[index].reps = reps
        plan[index].choose = choosing
    }

    private mutating func open(_ i: Int) {
        index = i
        guard let e = exercise else { return }
        if let n = e.warmAt, let x = e.warm?[n] {
            weight = x.w
            reps = x.r
            choosing = false
            return
        }
        weight = e.weight
        reps = e.reps
        choosing = e.choose
    }

    /// The next one that has sets left, down the list and then from its top.
    private mutating func nextExercise() {
        let order = Array(plan.indices.dropFirst(index + 1)) + Array(plan.indices.prefix(index + 1))
        open(order.first { !plan[$0].isDone }.map(lead) ?? plan.count)
    }

    /// Any exercise that has sets left can be the one now. During a rest it is the one after it.
    func canGo(_ i: Int) -> Bool { begun && !finished && plan.indices.contains(i) && !plan[i].isDone }
    mutating func go(_ i: Int) {
        guard canGo(i), i != index else { return }
        holdFrom = nil
        keepPlace()
        open(i)
    }

    /// One more exercise, now. What was on the screen comes right after it. One that is already in the workout is only opened, with one more set if it was done.
    var canAdd: Bool { begun && !finished && plan.count < 40 }
    mutating func add(_ x: DayPlan.Item) {
        guard canAdd, x.fine else { return }
        holdFrom = nil
        keepPlace()
        if let i = plan.firstIndex(where: { $0.name == x.n }) {
            if plan[i].isDone {
                plan[i].sets += 1
                effort[x.n] = nil
                skippedAsk.remove(x.n)
            }
            open(i)
            return
        }
        plan.insert(Exercise(name: x.n, weight: x.w ?? 0, reps: x.r, sets: x.s, lastWeight: x.lw, lastReps: x.lr, choose: x.w == nil, t: x.t), at: index)
        if let l = lastAt, l >= index { lastAt = l + 1 }
        open(index)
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
            // one that is held keeps its goal, also after a set that was cut short
            if !plan[i].timed { reps = last.reps }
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
        holdFrom = nil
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
    var step: String { "\(logs.count).\(index).\(restUntil != nil ? 1 : holdFrom != nil ? 2 : 0)" + (warmed > 0 ? ".\(warmed)" : "") + (swaps.map { ".s\($0)" } ?? "") }

    /// "חימום 1 מתוך 2", "סיבוב 1 מתוך 3" or "סט 1 מתוך 3".
    var place: String {
        guard let e = exercise else { return "" }
        if let n = e.warmAt { return "חימום \(n + 1) מתוך \(e.warm?.count ?? 0)" }
        return (pair == nil ? "סט" : "סיבוב") + " \(e.done + 1) מתוך \(e.sets)"
    }

    func live(now: Date, pulse: Int, zones: [Int]? = nil) -> Live {
        Live(id: id, at: now, step: step, started: started,
             ex: plan.map { .init(n: $0.name, d: $0.done, s: $0.sets, w: $0.choose ? nil : $0.weight, t: $0.t) },
             index: index, weight: weight, reps: reps, choosing: choosing,
             rest: restUntil, length: restLength, ask: asking,
             did: finished ? [] : logs.filter { $0.name == plan[index].name }.map { .init(w: $0.weight, r: $0.reps, t: $0.t) },
             fresh: fresh, sets: logs.count, pulse: pulse,
             z: zone(pulse, zones), hold: holdFrom, askT: askingTimed ? 1 : nil, change: changing?.name, drop: canDropSet,
             wm: warming ? 1 : nil, at2: place, then: pair?.then, two: paired ? 1 : nil, rn: restName,
             eq: others.isEmpty ? nil : others.map { .init(n: $0.n, w: $0.w, u: $0.n == exercise?.usual?.first?.name ? 1 : nil) })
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
        // while it is held, only its end can be told
        let holding = holdFrom != nil
        if holding, c.act == .numbers { return false }
        if !holding, let w = c.weight, (0...500).contains(w), c.act == .numbers || c.act == .done { weight = w; choosing = false }
        if !holding, let r = c.reps, (1...(exercise?.timed == true ? 900 : 200)).contains(r), c.act == .numbers || c.act == .done { reps = r }
        switch c.act {
        case .numbers: return true
        case .done:
            guard restUntil == nil, !choosing else { return false }
            if holding { stopHold(now: now) } else { finishSet(now: now) }
        case .hold:
            guard exercise?.timed == true, restUntil == nil, !choosing, !holding else { return false }
            startHold(now: now)
        case .cancel:
            guard holding else { return false }
            cancelHold()
        case .cool:
            guard warming else { return false }
            skipWarm()
        case .split:
            guard paired else { return false }
            split()
        case .plus: addSet()
        case .minus:
            guard canDropSet else { return false }
            dropSet()
        case .add:
            guard let x = c.item, x.fine, canAdd else { return false }
            add(x)
        case .swap:
            guard let n = c.name, others.contains(where: { $0.n == n }) else { return false }
            swap(n)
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
