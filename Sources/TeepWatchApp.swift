import Combine
import SwiftUI
import WatchKit
import WidgetKit

@MainActor
final class Store: ObservableObject {
    static let shared = Store()

    @Published var session: Session { didSet { save(); report(); tellPhone(); followReps(oldValue) } }
    /// The run of today, when today is a run.
    @Published private(set) var run: RunSession?
    private var clock: Task<Void, Never>?
    /// What TEEP on the phone said last, if it is about today.
    @Published private(set) var plan: DayPlan?
    /// The same, of any day: what can be chosen does not depend on the phone being near.
    @Published private var last: DayPlan?
    /// The day whose own workout was done on this watch. The phone may hear of it later.
    @Published private var doneDay: String? { didSet { if keep { UserDefaults.standard.set(doneDay, forKey: "doneDay") } } }
    @Published var choosing = false
    /// The list of the exercises of this workout is open.
    @Published var picking = false
    /// The list of exercises that can be added is open.
    @Published var adding = false
    /// The iPhone shows the workout, and said so not long ago.
    private var watchedUntil = Date.distantPast
    private var beats: AnyCancellable?
    /// What the iPhone heard last, and when.
    private var told = ""
    private var toldAt = Date.distantPast
    private let link = PhoneLink()
    /// The summary was closed. Kept, so that it does not come back when the app is opened again the same day.
    @Published var saved = false { didSet { if keep { UserDefaults.standard.set(saved, forKey: "saved") }; tellPhone() } }
    // The trial of counting repetitions
    private let motion = Motion()
    /// The set whose movement is read now.
    private var moving = ""
    struct Counted: Equatable { var reps: Int? }
    /// What the watch counted in the last set. It is only shown: the log is what the person says.
    @Published private(set) var counted: Counted?
    private let key = "session"
    private let keep: Bool
    let meter: Meter

    init() {
        let now = Date()
        let env = ProcessInfo.processInfo.environment
        meter = Meter(screen: env["TEEP_SCREEN"])
        if let screen = env["TEEP_SCREEN"] {
            keep = false
            session = Store.staged(screen, now: now)
            run = Store.stagedRun(screen, now: now)
            if ["start", "other", "otherplan", "otherflow", "add", "addlist", "set", "hold", "rest", "counted", "countednone", "countedask"].contains(screen) { last = Store.samplePlan(now) }
            if screen.hasPrefix("counted") { counted = Counted(reps: screen == "countednone" ? nil : 9) }
            // For the test of the talk with the iPhone: an invented workout, a real link.
            if env["TEEP_LINK"] != nil { startLink() }
            return
        }
        // For the test of the measuring: the invented workout, but with everything real around it.
        if env["TEEP_SAMPLE"] != nil {
            keep = false
            session = Session(plan: Session.sample, started: now)
            return
        }
        keep = true
        if let d = UserDefaults.standard.data(forKey: key),
           let s = try? JSONDecoder().decode(Session.self, from: d) {
            session = s
        } else {
            session = Session(plan: [], started: now)
        }
        saved = UserDefaults.standard.bool(forKey: "saved")
        if let d = UserDefaults.standard.data(forKey: "plan") { plan = DayPlan.read(d); last = plan }
        doneDay = UserDefaults.standard.string(forKey: "doneDay")
        if let d = UserDefaults.standard.data(forKey: "run") { run = try? JSONDecoder().decode(RunSession.self, from: d) }
        refresh()
        startLink()
        if let r = run, r.begun { if !r.finished { measure(); tickOn() } }
        else if session.begun && !session.finished { measure() }
        followReps(session)
    }

    private func startLink() {
        link.start(asked: { [weak self] in self?.obey($0) }) { [weak self] in if self?.keep == true { self?.receive($0) } }
        beats = meter.$pulse.removeDuplicates().receive(on: DispatchQueue.main).sink { [weak self] _ in self?.tellPhone() }
    }

    // MARK: the same workout on the iPhone

    private var live: Live? {
        run == nil && session.begun && !(session.finished && saved) ? session.live(now: Date(), pulse: meter.pulse, zones: zones) : nil
    }

    private func tellPhone() {
        let l = live
        // Every step is told, also when nobody looks at the TEEP app: the locked screen of the iPhone shows it. The pulse in between only twice a minute
        let word = l.map { "\($0.id) \($0.step) \($0.ex.count) \($0.sets) \($0.rest?.timeIntervalSince1970 ?? 0) \($0.now?.s ?? 0)" } ?? ""
        guard watchedUntil > Date() || word != told || (l != nil && Date().timeIntervalSince(toldAt) > 30) else { return }
        if link.show(l) { told = word; toldAt = Date() }
    }

    var zones: [Int]? { last?.zones }
    /// In which zone the pulse is now.
    var zoneNow: Int? { zone(meter.pulse, zones) }

    /// A press on the iPhone, or only a look.
    private func obey(_ c: LiveCommand) -> Live? {
        if c.act != .look, run == nil {
            var s = session
            if s.obey(c, now: Date()) {
                let ended = s.finished && !session.finished
                session = s
                if ended { Task { await meter.stop(keep: true) } }
                buzz(ended ? .success : .click)
            }
        }
        watchedUntil = Date().addingTimeInterval(25)
        return live
    }

    // MARK: the trial of counting repetitions

    /// Reads the wrist from the moment that a set is on the screen until it is logged. Never in a rest, a warm-up, a hold or a run.
    private func followReps(_ old: Session) {
        guard keep else { return }
        let s = session
        if s.id != old.id || s.logs.count != old.logs.count { counted = nil }
        if s.id == old.id, s.logs.count == old.logs.count + 1, let l = s.logs.last, l.t != 1, !moving.isEmpty { countReps(l, s) }
        let on = run == nil && s.begun && !s.finished && s.restUntil == nil && s.exercise?.timed == false && !s.warming
        let word = on ? "\(s.id) \(s.step)" : ""
        guard word != moving else { return }
        moving = word
        if on { motion.start() } else { motion.stop() }
    }

    private func countReps(_ l: SetLog, _ s: Session) {
        guard let m = motion.take() else { return }
        let id = s.id, sets = s.logs.count
        Task { [weak self] in
            let found = await Task.detached(priority: .utility) { () -> RepCount.Found in
                let f = RepCount.count(g: m.g, a: m.a)
                RepBox.save(RepTry(id: id, at: Int(l.at.timeIntervalSince1970), n: l.name, w: l.weight, r: l.reps, c: f.reps, sure: f.sure, d: RepTry.pack(g: m.g, a: m.a)))
                return f
            }.value
            guard let self else { return }
            self.link.sendMoves()
            if self.session.id == id, self.session.logs.count == sets { self.counted = Counted(reps: found.reps) }
        }
    }

    private func save() {
        guard keep, let d = try? JSONEncoder().encode(session) else { return }
        UserDefaults.standard.set(d, forKey: key)
    }

    private func receive(_ p: DayPlan) {
        let new = p != last
        if new || plan == nil { plan = p }
        last = p
        if new, let d = try? JSONEncoder().encode(p) { UserDefaults.standard.set(d, forKey: "plan") }
        refresh()
        if new { showOnFace() }
        #if DEBUG
        try? "\(plan?.title ?? "none") \(plan?.ex.count ?? 0) \(canBegin)".write(to: URL.documentsDirectory.appending(path: "plan.txt"), atomically: true, encoding: .utf8)
        #endif
    }

    func askPlan() { link.askPlan() }

    /// What only Strava needs. The iPhone keeps it from the TEEP page.
    private func detail(from start: Date, to end: Date, _ title: String?) -> WorkoutResult.Detail {
        let p = meter.pulses(from: start)
        return .init(start: start.timeIntervalSince1970, secs: max(1, Int(end.timeIntervalSince(start).rounded())), title: title,
                     cal: meter.calories > 0 ? meter.calories : nil, at: p?.at, hr: p?.hr)
    }

    /// The watch face shows the same plan. After a workout it says done at once, without waiting for the phone.
    private func showOnFace(done: Bool = false) {
        guard keep else { return }
        var p = plan
        if done || isDone { p?.done = true }
        Today.write(p)
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// Puts today's workout on the screen. A workout that is going on is never touched.
    func refresh(now: Date = Date()) {
        guard keep else { return }
        let today = dayText(now)
        if let r = run, r.begun {
            let over = r.finished || now.timeIntervalSince(r.stepAt) > 3 * 3600
            guard over, dayText(r.started) != today else { return }
            if !r.finished { finishRun(now: r.stepAt) }
            run = nil
            saved = false
        }
        if session.begun {
            let last = session.logs.last?.at ?? session.started
            let over = session.finished || now.timeIntervalSince(last) > 3 * 3600
            guard over, dayText(session.started) != today else { return }
            if !session.sent, var r = session.result { r.detail = detail(from: session.started, to: last, session.title); link.send(r) }
            Task { await meter.stop(keep: true) }
            saved = false
        }
        if plan?.day != today { plan = last?.on(today) }
        let steps = plan?.kind == "run" ? plan?.run ?? [] : []
        if steps.isEmpty { run = nil }
        else if run?.steps != steps || run?.day != today { run = RunSession(steps: steps, day: today, started: now) }
        keepRun()
        let next = plan.map { Session($0, started: now) } ?? Session(plan: [], started: now)
        if session.begun || session.plan != next.plan || session.day != next.day || session.rest != next.rest { session = next }
    }

    /// A finished workout goes to TEEP by itself, right after the last question.
    private func report() {
        guard keep, session.begun, session.finished, session.asking == nil, !session.sent, var r = session.result else { return }
        r.detail = detail(from: session.started, to: session.logs.last?.at ?? Date(), session.title)
        link.send(r)
        session.sent = true
        if session.extra == nil { ownDone() }
    }

    private func ownDone() {
        doneDay = dayText(Date())
        showOnFace(done: true)
    }

    /// The workout of today itself was done.
    var isDone: Bool { plan?.done == true || doneDay == dayText(Date()) }
    var canBegin: Bool { if let r = run { return !r.begun && !isDone }; return !session.begun && !session.plan.isEmpty && !isDone }
    private var busy: Bool { run.map { $0.begun && !$0.finished } ?? (session.begun && !session.finished) }

    // MARK: another workout

    /// What can be chosen now, whatever the plan of today says.
    var others: [DayPlan.Other] { last?.others(today: dayText(Date()), done: isDone) ?? [] }

    func start(_ o: DayPlan.Other) {
        guard !busy else { return }
        let now = Date()
        saved = false
        if let steps = o.run {
            var r = RunSession(steps: steps, day: dayText(now), started: now)
            r.extra = o.id
            run = r
            startRun()
        } else {
            run = nil
            keepRun()
            session = Session(o, day: dayText(now), rest: last?.rest ?? 90, started: now)
            startSets()
        }
    }

    /// The summary was closed. After a workout from the list, the workout of today comes back.
    func close() {
        if run.map({ $0.extra != nil }) ?? (session.extra != nil) { home() } else { saved = true }
    }

    private func home() {
        run = nil
        session = Session(plan: [], started: Date())
        saved = false
        keepRun()
        refresh()
    }

    private func measure() {
        let running = run != nil
        Task { await meter.start(running: running) }
    }

    // MARK: runs

    private func keepRun() {
        guard keep else { return }
        UserDefaults.standard.set(run.flatMap { try? JSONEncoder().encode($0) }, forKey: "run")
    }

    /// Looks at the run once a second. The workout recording keeps the app awake for it.
    private func tickOn() {
        clock?.cancel()
        clock = Task { [weak self] in
            var n = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self, !Task.isCancelled, self.tick() else { return }
                n += 1
                if n % 10 == 0 { self.keepRun() }
            }
        }
    }

    private func tick() -> Bool {
        guard var r = run, r.begun, !r.finished else { return false }
        let e = r.tick(now: Date(), distance: meter.distance, pulse: meter.pulse)
        run = r
        switch e {
        case .next: call(); keepRun()
        case .finished: finishRun(now: Date())
        case .tooFast, .highPulse: call(.directionDown)
        case .tooSlow: call(.directionUp)
        case .back: buzz(.success)
        case nil: break
        }
        return e != .finished
    }

    /// One tap was too weak to notice in a real workout, so the end of a rest or of a step is told three times, and so is a warning in a run.
    private func call(_ h: WKHapticType = .notification) {
        Task {
            for i in 0..<3 {
                if i > 0 { try? await Task.sleep(for: .milliseconds(900)) }
                buzz(h)
            }
        }
    }

    private func buzz(_ h: WKHapticType) { WKInterfaceDevice.current().play(h) }

    func nextStep() {
        guard var r = run, r.begun, !r.finished else { return }
        r.skip(now: Date())
        run = r
        if r.finished { finishRun(now: Date()) } else { buzz(.click); keepRun() }
    }

    private func finishRun(now: Date) {
        guard var r = run else { return }
        r.end(now: now)
        clock?.cancel()
        if keep, !r.sent, var w = r.result(pulse: meter.average, highest: meter.highest) { w.detail = detail(from: r.started, to: r.ended ?? now, nil); link.send(w); r.sent = true; if r.extra == nil { ownDone() } }
        run = r
        keepRun()
        buzz(.success)
        Task { await meter.stop(keep: true) }
    }

    private func endRunNow() {
        guard let r = run else { return }
        if r.distance >= 50 || r.laps.contains(where: { $0.t >= 60 }) { finishRun(now: Date()); return }
        clock?.cancel()
        if r.extra != nil { home() } else {
            run = RunSession(steps: r.steps, day: r.day, started: Date())
            keepRun()
        }
        buzz(.stop)
        Task { await meter.stop(keep: false) }
    }

    func begin() {
        guard canBegin else { return }
        if run != nil { startRun() } else { startSets() }
    }

    private func startRun() {
        guard var r = run else { return }
        r.begin(now: Date())
        run = r
        keepRun()
        buzz(.start)
        measure()
        tickOn()
    }

    private func startSets() {
        session.begin(now: Date())
        WKInterfaceDevice.current().play(.start)
        measure()
    }

    /// Ends early. With no set done there is nothing to keep, and the start screen comes back.
    func endNow() {
        if run != nil { endRunNow(); return }
        let any = !session.logs.isEmpty
        if any { session.endNow() } else if session.extra != nil { home() } else {
            var again = Session(plan: session.plan.map { var e = $0; e.warmDone = nil; return e }, started: Date())
            again.day = session.day
            again.rest = session.rest
            again.title = session.title
            session = again
        }
        WKInterfaceDevice.current().play(.stop)
        Task { await meter.stop(keep: any) }
    }

    func finishSet() {
        guard !session.choosing else { WKInterfaceDevice.current().play(.failure); return }
        session.finishSet(now: Date())
        if session.finished { Task { await meter.stop(keep: true) } }
        WKInterfaceDevice.current().play(session.finished ? .success : .click)
    }

    // MARK: an exercise that is held for time

    func startHold() {
        guard !session.choosing else { buzz(.failure); return }
        session.startHold(now: Date())
        buzz(.click)
    }

    func stopHold() {
        session.stopHold(now: Date())
        afterSet()
    }

    func cancelHold() {
        session.cancelHold()
        buzz(.click)
    }

    /// The count begins after the seconds to get into place.
    func holdBegins() { buzz(.start) }

    /// The goal was reached. Told three times, because the eyes are on the floor.
    func holdOver() {
        guard session.holdFrom != nil else { return }
        session.holdOver(now: Date())
        if session.finished { afterSet() } else { call() }
    }

    private func afterSet() {
        if session.finished { Task { await meter.stop(keep: true) } }
        buzz(session.finished ? .success : .click)
    }

    // MARK: an exercise that is not in the plan

    /// The person's own exercises, without what is in this workout already.
    var known: [DayPlan.Item] { (last?.names ?? []).filter { n in !session.plan.contains { $0.name == n.n } } }
    var catalog: DayPlan.Catalog? { last?.cat }

    func add(_ x: DayPlan.Item) {
        guard session.canAdd else { return }
        session.add(x)
        buzz(.click)
    }

    /// Any name, typed or spoken on the watch.
    func add(name: String, timed: Bool) {
        let n = name.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !n.isEmpty else { return }
        add(DayPlan.Item(n: String(n.prefix(60)), w: timed ? 0 : nil, r: timed ? 30 : catalog?.r ?? 10, s: catalog?.s ?? 3, t: timed ? 1 : nil))
    }

    func skipWarm() {
        session.skipWarm()
        buzz(.click)
    }

    func split() {
        session.split()
        buzz(.click)
    }

    func addSet() {
        session.addSet()
        WKInterfaceDevice.current().play(.click)
    }

    func go(_ i: Int) {
        guard session.canGo(i) else { return }
        session.go(i)
        WKInterfaceDevice.current().play(.click)
    }

    func dropSet() {
        guard session.canDropSet else { return }
        session.dropSet()
        if session.finished { Task { await meter.stop(keep: true) } }
        WKInterfaceDevice.current().play(session.finished ? .success : .click)
    }

    /// One press of the action button: start, finish the set, or end the rest.
    func forward() {
        if let r = run { if r.begun { nextStep() } else { begin() } }
        else if !session.begun { begin() }
        else if session.restUntil != nil { session.endRest() }
        else if session.holdFrom != nil { stopHold() }
        else if session.exercise?.timed == true { startHold() }
        else if !session.finished { finishSet() }
    }

    func restOver() {
        guard session.restUntil != nil else { return }
        session.endRest()
        call()
    }

    static func stagedRun(_ screen: String, now: Date) -> RunSession? {
        guard screen.hasPrefix("run") else { return nil }
        if screen == "runflow" {
            return RunSession(steps: [RunStep(n: "חימום", t: 5), RunStep(n: "עבודה", m: 400, lo: 290, hi: 300, i: 1, of: 1), RunStep(n: "קירור", t: 5)], started: now)
        }
        var r = RunSession(steps: screen == "runeasy" ? [RunStep(n: "ריצה", m: 6000, hr: 150)] : RunSession.sample, started: now)
        if screen == "runstart" { return r }
        // 5:00 for a kilometer, or 4:30 in the picture of going too fast
        let speed = 1000.0 / (screen == "runfast" ? 270 : screen == "runslow" ? 325 : 295)
        let lengths: [String: Double] = ["runwork": 660, "runfast": 660, "runslow": 660, "runhigh": 300, "runrest": 760, "runeasy": 1104, "rundone": 1500]
        let length = lengths[screen] ?? 0
        let from = now.addingTimeInterval(-length)
        r.begin(now: from)
        for s in stride(from: 1.0, through: length, by: 1) { _ = r.tick(now: from.addingTimeInterval(s), distance: s * speed, pulse: screen == "runhigh" ? 152 : 120) }
        if r.off != nil { r.told = .distantFuture }
        if screen == "rundone" { r.end(now: now) }
        return r
    }

    /// An invented day of rest, with everything that can be chosen on it.
    static func samplePlan(_ now: Date) -> DayPlan {
        let a = Session.sample.map { DayPlan.Item(n: $0.name, w: $0.weight, r: $0.reps, s: $0.sets, lw: $0.lastWeight, lr: $0.lastReps) }
        let b = [DayPlan.Item(n: "לחיצת רגליים במכונה", w: 80, r: 10, s: 1)]
        return DayPlan(v: 1, day: dayText(now), title: "מנוחה", kind: "rest", done: false, rest: 90, ex: [],
                       more: [.init(id: "A", title: "A · פלג גוף עליון", ex: a), .init(id: "B", title: "B · רגליים", ex: b),
                              .init(id: "E", title: "ריצה קלה", ex: [], run: [RunStep(n: "ריצה", m: 6000, hr: 150)])],
                       names: [.init(n: "פלאנק צידי עם משקולות", w: 10, r: 40, s: 3, t: 1), .init(n: "פטישים", w: 12.5, r: 10, s: 3)],
                       cat: .init(r: 10, s: 3, l: [.init(g: "חזה", n: ["פרפר במכונה", "שכיבות סמיכה*"]), .init(g: "גב", n: ["מתח*", "פולאובר בכבל בידיים ישרות"]), .init(g: "כתפיים", n: ["לחיצת ארנולד"]),
                                                       .init(g: "בטן וליבה", n: ["פלאנק~*", "פלאנק צידי עם משקולות~", "כפיפות בטן בכבל"])]),
                       zones: [100, 120, 140, 160])
    }

    /// Puts the app on one screen, for the pictures.
    static func staged(_ screen: String, now: Date) -> Session {
        var s = Session(plan: Session.sample, started: now.addingTimeInterval(-44 * 60))
        s.begun = screen != "start" && screen != "none" && !screen.hasPrefix("other")
        if screen == "none" || screen.hasPrefix("other") { return Session(plan: [], started: now) }
        if screen == "choose" {
            s = Session(plan: [Exercise(name: "סקוואט במכונת סמית", weight: 0, reps: 8, sets: 3, choose: true)], started: s.started)
            s.begun = true
        }
        if ["hold", "holdset", "holdflow"].contains(screen) {
            s = Session(plan: [Exercise(name: "פלאנק צידי עם משקולות", weight: 10, reps: screen == "holdflow" ? 5 : 40, sets: 2, lastWeight: 10, lastReps: 35, t: 1)] + Session.sample, started: s.started)
            s.begun = true
            if screen == "hold" { s.holdFrom = now.addingTimeInterval(-13) }
            return s
        }
        if screen.hasPrefix("warm") || screen.hasPrefix("super") {
            var l = Session.sample
            if screen.hasPrefix("warm") { l[0].warm = [.init(w: 30, r: 8), .init(w: 45, r: 5)] } else { l[0].group = 1; l[1].group = 1 }
            s = Session(plan: l, started: s.started)
            s.begun = true
            if screen == "warmrest" { s.finishSet(now: now) }
            if ["super2", "superrest"].contains(screen) { s.finishSet(now: now.addingTimeInterval(-60)) }
            if screen == "superrest" { s.finishSet(now: now) }
            return s
        }
        func sets(_ n: Int) { for _ in 0..<n { s.finishSet(now: now); s.endRest() } }
        switch screen {
        case "set", "menu", "pick", "add", "addlist": sets(1)
        case "rest", "counted", "countednone":
            sets(1)
            s.finishSet(now: now)
            s.restUntil = now.addingTimeInterval(68)
        case "next", "countedask":
            sets(2)
            s.finishSet(now: now)
            s.restUntil = now.addingTimeInterval(68)
        case "ask": sets(12)
        case "done":
            sets(12)
            s.answer(.few)
        default: s.started = now
        }
        return s
    }
}

@main
struct TeepWatchApp: App {
    @StateObject private var store = Store.shared
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            NavigationStack { MainView() }
                .environmentObject(store)
                .environmentObject(store.meter)
                .environment(\.layoutDirection, .rightToLeft)
                .environment(\.locale, Locale(identifier: "he"))
                .onChange(of: phase) { _, p in if p == .active { store.refresh(); store.askPlan() } }
        }
    }
}

struct MainView: View {
    @EnvironmentObject var store: Store
    @State private var asking = false

    private var title: String {
        if let r = store.run {
            if !r.begun { return "היום" }
            guard let s = r.step else { return store.saved ? "היום" : "סיום" }
            if let i = s.i, let n = s.of { return "\(s.n) \u{2066}\(i)/\(n)\u{2069}" }
            return s.n
        }
        let s = store.session
        if !s.begun { return "היום" }
        if s.finished { return store.saved && s.asking == nil ? "היום" : "סיום" }
        return s.restUntil != nil ? s.restName : s.holdFrom != nil ? "מחזיקים" : s.place
    }

    @ViewBuilder private var today: some View {
        if let r = store.run {
            if !r.begun || (r.finished && store.saved) { StartView() } else if r.finished { RunDoneView(run: r) } else { RunView(run: r) }
        }
        else if !store.session.begun { StartView() }
        else if store.session.finished && store.session.asking != nil { AskView() }
        else if store.session.finished && store.saved { StartView() }
        else if store.session.finished { DoneView() }
        else if store.session.restUntil != nil { RestView() }
        else if store.session.holdFrom != nil { HoldView() }
        else { SetView() }
    }

    var body: some View {
        // The height is given, so a full screen reaches the bottom edge just like a half empty one.
        GeometryReader { g in
            ZStack {
                #if DEBUG
                if ProcessInfo.processInfo.environment["TEEP_SCREEN"] == "face" { FaceSheet() } else { today }
                #else
                today
                #endif
            }
            .frame(width: g.size.width, height: g.size.height + g.safeAreaInsets.bottom - 7)
        }
        .sheet(isPresented: $asking) { StopView() }
        .sheet(isPresented: $store.picking) { PickView { store.picking = false }.environmentObject(store) }
        .sheet(isPresented: $store.choosing) { ChooseView().environmentObject(store) }
        .sheet(isPresented: $store.adding) { AddView().environmentObject(store) }
        #if DEBUG
        .onAppear { if ["add", "addlist"].contains(ProcessInfo.processInfo.environment["TEEP_SCREEN"]) { store.adding = true }; if ProcessInfo.processInfo.environment["TEEP_SCREEN"] == "menu" { asking = true }; if ProcessInfo.processInfo.environment["TEEP_SCREEN"] == "pick" || ProcessInfo.processInfo.environment["TEEP_SCREEN"] == "superpick" { store.picking = true }; if ["other", "otherplan"].contains(ProcessInfo.processInfo.environment["TEEP_SCREEN"]) { store.choosing = true } }
        #endif
        .font(.system(size: 15, weight: .semibold))
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                if store.run.map({ $0.begun && !$0.finished }) ?? (store.session.begun && !store.session.finished) {
                    Button { asking = true } label: {
                        HStack(spacing: 5) {
                            Text(title).accessibilityIdentifier("step")
                            Image(systemName: "ellipsis")
                        }
                        .fixedSize().padding(.vertical, 8).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("menu")
                } else {
                    Text(title).fixedSize()
                }
            }
        }
        .foregroundStyle(Color.paper)
        .containerBackground(Color.ink, for: .navigation)
    }
}

#if DEBUG
/// The looks of the watch face, for the pictures.
struct FaceSheet: View {
    var body: some View {
        VStack(spacing: 10) {
            FaceWide(plan: plan("strength", "אימון כוח", ex: 4))
            FaceWide(plan: plan("run", "3×400 מ׳", run: RunSession.sample))
            FaceWide(plan: nil)
            HStack(spacing: 16) {
                FaceRound(plan: plan("strength", "")); FaceRound(plan: plan("run", "")); FaceRound(plan: plan("rest", "")); FaceRound(plan: plan("other", ""))
            }
        }
        .padding(.horizontal, 12)
    }
    private func plan(_ kind: String, _ title: String, ex: Int = 0, run: [RunStep]? = nil) -> DayPlan {
        DayPlan(v: 1, day: "2026-01-01", title: title, kind: kind, done: false, rest: 90, ex: (0..<ex).map { .init(n: "\($0)", w: 40, r: 8, s: 3) }, run: run)
    }
}
#endif
