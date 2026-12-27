import Foundation

/// One run: its steps, where we are, and when to say something. No screen code, so it is tested on its own.
struct RunSession: Codable, Equatable {
    enum Event: Equatable { case next, finished, tooFast, tooSlow, highPulse, back }
    enum Feel: String, Codable { case fast, slow, pulse }
    struct Point: Codable, Equatable { var at: Date; var m: Double }

    var id = UUID().uuidString
    var day = ""
    /// It was chosen from the list, on top of the plan of the day.
    var extra: String?
    var sent = false
    var steps: [RunStep]
    var started: Date
    var begun = false
    var ended: Date?
    var index = 0
    /// When and where (meters from the start) the current step began.
    var stepAt: Date
    var stepFrom = 0.0
    var distance = 0.0
    var laps: [RunResult.Lap] = []
    var points: [Point] = []
    var off: Feel?
    var offSince: Date?
    var told: Date?
    /// The pulse or the pace that was told about.
    var toldNumber: Double?
    /// What was told about and has not come back to the range yet, and since when it is fine again.
    var warned: Feel?
    var fineSince: Date?

    init(steps: [RunStep], day: String = "", started: Date) {
        self.steps = steps
        self.day = day
        self.started = started
        stepAt = started
    }

    var finished: Bool { ended != nil }
    var step: RunStep? { finished || index >= steps.count ? nil : steps[index] }

    mutating func begin(now: Date) {
        guard !begun else { return }
        begun = true
        started = now
        stepAt = now
    }

    /// Seconds or meters that are left in this step.
    func left(now: Date) -> Double {
        if let t = step?.t { return max(0, t - now.timeIntervalSince(stepAt)) }
        if let m = step?.m { return max(0, m - (distance - stepFrom)) }
        return 0
    }
    func share(now: Date) -> Double {
        guard let whole = step?.t ?? step?.m, whole > 0 else { return 0 }
        return min(1, left(now: now) / whole)
    }

    /// Seconds for a kilometer over the last half a minute. Nothing while there is too little to go by.
    func pace(now: Date) -> Double? {
        guard let a = points.first, let b = points.last, now.timeIntervalSince(b.at) < 15 else { return nil }
        let t = b.at.timeIntervalSince(a.at), m = b.m - a.m
        guard t >= 10, m >= 15 else { return nil }
        return t / m * 1000
    }

    /// GPS on the wrist jumps by a few seconds, so the watch speaks up only this far outside the range.
    static let slack = 5.0

    private func feel(now: Date, pulse: Int) -> Feel? {
        guard let s = step, now.timeIntervalSince(stepAt) >= 20 else { return nil }
        if let lo = s.lo, let hi = s.hi, let p = pace(now: now) {
            if p < lo - RunSession.slack { return .fast }
            if p > hi + RunSession.slack { return .slow }
        }
        // after a warning it has to come down a little under the limit, so that the watch does not chatter around it
        if let top = s.hr, pulse > (warned == .pulse ? top - 2 : top) { return .pulse }
        return nil
    }

    /// Whether the warning still fills the screen.
    func warns(now: Date) -> Bool {
        guard off != nil, let told else { return false }
        return now.timeIntervalSince(told) < 6
    }

    /// Called every second with the whole distance so far.
    mutating func tick(now: Date, distance d: Double, pulse: Int) -> Event? {
        guard begun, !finished else { return nil }
        if d > distance || points.isEmpty {
            distance = max(distance, d)
            points.append(Point(at: now, m: distance))
        }
        points.removeAll { now.timeIntervalSince($0.at) > 30 }
        var moved = false
        while let s = step {
            if let m = s.m, distance - stepFrom >= m { close(at: now, m: stepFrom + m) }
            else if let t = s.t, now.timeIntervalSince(stepAt) >= t { close(at: stepAt.addingTimeInterval(t), m: distance) }
            else { break }
            moved = true
        }
        if finished { return .finished }
        if moved { return .next }

        let f = feel(now: now, pulse: pulse)
        if f != off { off = f; offSince = f == nil ? nil : now }
        guard let f else { return fine(now: now, pulse: pulse) ? .back : nil }
        fineSince = nil
        guard let since = offSince, now.timeIntervalSince(since) >= 8 else { return nil }
        if warned == f, let told, now.timeIntervalSince(told) < 30 { return nil }
        told = now
        warned = f
        toldNumber = f == .pulse ? Double(pulse) : pace(now: now)
        switch f {
        case .fast: return .tooFast
        case .slow: return .tooSlow
        case .pulse: return .highPulse
        }
    }

    /// True once, when it is back in the range for five seconds after a warning. No measurement is not "back".
    private mutating func fine(now: Date, pulse: Int) -> Bool {
        guard let w = warned, w == .pulse ? pulse > 0 : pace(now: now) != nil else { fineSince = nil; return false }
        guard let since = fineSince else { fineSince = now; return false }
        guard now.timeIntervalSince(since) >= 5 else { return false }
        warned = nil; fineSince = nil; told = nil
        return true
    }

    /// Goes on to the next step before this one is over.
    mutating func skip(now: Date) {
        guard begun, !finished else { return }
        close(at: now, m: distance)
    }

    /// Ends the run here. The part of the step that was done counts.
    mutating func end(now: Date) {
        guard begun, !finished else { return }
        lap(at: now, m: distance)
        ended = now
    }

    private mutating func lap(at: Date, m: Double) {
        guard let s = step else { return }
        let l = RunResult.Lap(n: s.n, m: max(0, m - stepFrom).rounded(), t: max(0, at.timeIntervalSince(stepAt)).rounded())
        if l.t >= 1 { laps.append(l) }
    }

    private mutating func close(at: Date, m: Double) {
        lap(at: at, m: m)
        index += 1
        stepAt = at
        stepFrom = m
        // the pace of the last step says nothing about this one
        points = points.last.map { [$0] } ?? []
        off = nil; offSince = nil; told = nil; warned = nil; fineSince = nil
        if index >= steps.count { ended = at }
    }

    var seconds: Double { (ended ?? started).timeIntervalSince(started) }

    /// What goes back to TEEP. Nothing for a run that did not really happen.
    func result(pulse: Int, highest: Int) -> WorkoutResult? {
        guard finished, !day.isEmpty, distance >= 200, seconds >= 60 else { return nil }
        return WorkoutResult(id: id, day: day, sets: [], eff: [:],
                             run: RunResult(m: distance.rounded(), t: seconds.rounded(), hr: pulse > 0 ? pulse : nil, top: highest > 0 ? highest : nil, laps: laps))
    }

    /// An invented workout: warm up, three times 400 meters, cool down.
    static let sample: [RunStep] = {
        var l = [RunStep(n: "חימום", t: 600, hr: 140)]
        for i in 1...3 {
            l.append(RunStep(n: "עבודה", m: 400, lo: 290, hi: 300, i: i, of: 3))
            l.append(RunStep(n: "התאוששות", t: 90, i: i, of: 3))
        }
        return l + [RunStep(n: "קירור", t: 300)]
    }()
}

func paceText(_ s: Double) -> String {
    let n = Int(s.rounded())
    return String(format: "%d:%02d", n / 60, n % 60)
}
