import Foundation

struct Exercise: Codable, Equatable {
    var name: String
    var weight: Double
    var reps: Int
    var sets: Int
    /// The last time: weight and reps of the first set.
    var lastWeight: Double?
    var lastReps: Int?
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
    static let restSeconds: TimeInterval = 90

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
    var restLength: TimeInterval = Session.restSeconds

    init(plan: [Exercise], started: Date) {
        self.plan = plan
        self.started = started
        weight = plan.first?.weight ?? 0
        reps = plan.first?.reps ?? 0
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
        guard let e = exercise, restUntil == nil else { return }
        logs.append(SetLog(name: e.name, weight: weight, reps: reps, at: now))
        setsDone += 1
        if setsDone >= e.sets {
            index += 1
            setsDone = 0
            if let next = exercise {
                weight = next.weight
                reps = next.reps
            }
        }
        if !finished {
            restLength = Session.restSeconds
            restUntil = now.addingTimeInterval(restLength)
        }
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
