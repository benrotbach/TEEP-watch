import Foundation
import WatchConnectivity

/// The iPhone's side of the talk with the watch.
final class WatchLink: NSObject, WCSessionDelegate {
    static let shared = WatchLink()
    /// Workouts from the watch that the TEEP page has not stored yet.
    let inbox = Outbox(key: "inbox")
    var arrived: (@MainActor () -> Void)?
    private var plan: Data?
    /// The same plan, read. It is kept for the next opening, because the lists are needed before the page has loaded.
    @MainActor private(set) lazy var day: DayPlan? = UserDefaults.standard.data(forKey: "lastPlan").flatMap(DayPlan.read)

    func start() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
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
    /// For the check with two simulators.
    nonisolated(unsafe) static var trouble = "none"
    var state: String {
        let s = WCSession.default
        return "activated \(s.activationState == .activated) paired \(s.isPaired) installed \(s.isWatchAppInstalled) reachable \(s.isReachable) trouble \(WatchLink.trouble)"
    }
    #endif

    func session(_ s: WCSession, didReceiveMessage m: [String: Any]) {
        guard let d = m["live"] as? Data else { return }
        Task { @MainActor in LiveDesk.shared.take(Live.read(d)) }
    }
    func sessionReachabilityDidChange(_ s: WCSession) { Task { @MainActor in LiveDesk.shared.near() } }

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
    }

    func session(_ s: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        Task { @MainActor in self.push(); LiveDesk.shared.near() }
    }
    func sessionWatchStateDidChange(_ s: WCSession) { Task { @MainActor in self.push() } }
    func sessionDidBecomeInactive(_ s: WCSession) {}
    func sessionDidDeactivate(_ s: WCSession) { s.activate() }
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
