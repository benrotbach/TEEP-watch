import Foundation
import WatchConnectivity

/// The iPhone's side of the talk with the watch.
final class WatchLink: NSObject, WCSessionDelegate {
    static let shared = WatchLink()
    /// Workouts from the watch that the TEEP page has not stored yet.
    let inbox = Outbox(key: "inbox")
    var arrived: (@MainActor () -> Void)?
    private var plan: Data? = UserDefaults.standard.data(forKey: "lastPlan")
    /// The same plan, read. It is kept for the next opening, because the lists are needed before the page has loaded.
    @MainActor private(set) lazy var day: DayPlan? = UserDefaults.standard.data(forKey: "lastPlan").flatMap(DayPlan.read)

    func start() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    /// The app is in front again. A link that did not open is opened again: until now it was tried only once, when the app started.
    @MainActor func wake() {
        guard WCSession.isSupported() else { return }
        if WCSession.default.activationState == .activated { push() } else { WCSession.default.activate() }
    }

    /// Asks the watch, or tells it what was pressed. True when it answered; no workout = nil.
    @MainActor func ask(_ c: LiveCommand, _ answer: @escaping @MainActor (Bool, Live?) -> Void) {
        let s = WCSession.default
        guard s.activationState == .activated, s.isReachable, let d = try? JSONEncoder().encode(c) else { answer(false, nil); return }
        s.sendMessage(["do": d], replyHandler: { r in
            let l = r["live"] as? Data
            Task { @MainActor in answer(l != nil, l.flatMap(Live.read)) }
        }, errorHandler: { e in
            #if DEBUG
            WatchLink.trouble = "\((e as NSError).domain) \((e as NSError).code)"
            #endif
            Task { @MainActor in answer(false, nil) }
        })
    }

    #if DEBUG
    /// For the check with two simulators: an invented plan of yesterday that knows today. "keep" = the watch has to ask for it, "send" = it is sent.
    @MainActor func tryPlan(_ how: String) {
        let now = Date(), old = dayText(now.addingTimeInterval(-86_400))
        let p = DayPlan(v: 1, day: old, title: "yesterday", kind: "rest", done: false, rest: 90, ex: [],
                        next: [.init(day: dayText(now), title: how, kind: "strength", ex: [.init(n: "Row", w: 40, r: 8, s: 3)], own: "B")])
        guard let d = try? JSONEncoder().encode(p) else { return }
        if how == "keep" { UserDefaults.standard.set(d, forKey: "lastPlan") } else { send(plan: d) }
        Task { @MainActor in
            var all = "", before = ""
            for i in 0..<400 {
                let line = "\(state) questions \(WatchLink.questions) opening \(WatchLink.opening)"
                if line != before { all += "\(how) \(i * 5)s \(line)\n"; before = line }
                try? all.write(to: URL.documentsDirectory.appending(path: "link.txt"), atomically: true, encoding: .utf8)
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }
    /// For the check with two simulators.
    nonisolated(unsafe) static var trouble = "none"
    nonisolated(unsafe) static var questions = 0
    nonisolated(unsafe) static var opening = "no answer"
    var state: String {
        let s = WCSession.default
        return "activated \(s.activationState == .activated) paired \(s.isPaired) installed \(s.isWatchAppInstalled) reachable \(s.isReachable) trouble \(WatchLink.trouble)"
    }
    #endif

    func session(_ s: WCSession, didReceiveMessage m: [String: Any]) {
        guard let d = m["live"] as? Data else { return }
        Task { @MainActor in LiveDesk.shared.take(Live.read(d)) }
    }
    func sessionReachabilityDidChange(_ s: WCSession) { Task { @MainActor in self.push(); LiveDesk.shared.near() } }
    /// The watch was opened and asks for the plan. This works also when the page is not loaded: the last plan is kept, with the days after it.
    func session(_ s: WCSession, didReceiveMessage m: [String: Any], replyHandler: @escaping ([String: Any]) -> Void) {
        #if DEBUG
        WatchLink.questions += 1
        #endif
        guard m["want"] as? String == "plan", let d = UserDefaults.standard.data(forKey: "lastPlan") else { replyHandler([:]); return }
        replyHandler(["plan": d])
    }

    /// Only the newest plan counts, so it goes as the "context": the watch gets it even if it is asleep now.
    @MainActor func send(plan d: Data) {
        plan = d
        day = DayPlan.read(d)
        UserDefaults.standard.set(d, forKey: "lastPlan")
        push()
    }

    private func push() {
        let s = WCSession.default
        guard let plan, s.activationState == .activated, s.isPaired, s.isWatchAppInstalled else { return }
        try? s.updateApplicationContext(["plan": plan])
        // the system brings the context when it finds the time. A watch that is awake gets the plan at once
        if s.isReachable { s.sendMessage(["plan": plan], replyHandler: { _ in }, errorHandler: { _ in }) }
    }

    func session(_ s: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        #if DEBUG
        WatchLink.opening = "\(state.rawValue) \(error.map { "\($0)" } ?? "")"
        #endif
        Task { @MainActor in self.push(); LiveDesk.shared.near() }
    }
    func sessionWatchStateDidChange(_ s: WCSession) { Task { @MainActor in self.push() } }
    func sessionDidBecomeInactive(_ s: WCSession) {}
    func sessionDidDeactivate(_ s: WCSession) { s.activate() }
    /// A set of the trial of counting repetitions. The system deletes the file right after this, so it is read here.
    func session(_ s: WCSession, didReceive file: WCSessionFile) {
        if let t = RepBox.read(file.fileURL) { RepBox.save(t) }
    }
    func session(_ s: WCSession, didReceiveUserInfo info: [String: Any]) {
        guard let d = info["workout"] as? Data, d.count < 100_000, var r = try? JSONDecoder().decode(WorkoutResult.self, from: d) else { return }
        let whole = r
        // the pulse of the workout is only for Strava, and the page does not need it
        r.detail = nil
        let e = JSONEncoder()
        e.outputFormatting = .sortedKeys
        guard let short = try? e.encode(r) else { return }
        inbox.add(short)
        Task { @MainActor in
            self.arrived?()
            Strava.shared.take(whole)
        }
    }
}
