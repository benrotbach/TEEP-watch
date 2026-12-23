import Foundation
import WatchConnectivity

/// The iPhone's side of the talk with the watch.
final class WatchLink: NSObject, WCSessionDelegate {
    static let shared = WatchLink()
    /// Workouts from the watch that the TEEP page has not stored yet.
    let inbox = Outbox(key: "inbox")
    var arrived: (@MainActor () -> Void)?
    private var plan: Data?

    func start() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    /// Only the newest plan counts, so it goes as the "context": the watch gets it even if it is asleep now.
    @MainActor func send(plan d: Data) {
        plan = d
        push()
    }

    private func push() {
        let s = WCSession.default
        guard let plan, s.activationState == .activated, s.isPaired, s.isWatchAppInstalled else { return }
        try? s.updateApplicationContext(["plan": plan])
    }

    func session(_ s: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        Task { @MainActor in self.push() }
    }
    func sessionWatchStateDidChange(_ s: WCSession) { Task { @MainActor in self.push() } }
    func sessionDidBecomeInactive(_ s: WCSession) {}
    func sessionDidDeactivate(_ s: WCSession) { s.activate() }
    func session(_ s: WCSession, didReceiveUserInfo info: [String: Any]) {
        guard let d = info["workout"] as? Data, d.count < 100_000, (try? JSONDecoder().decode(WorkoutResult.self, from: d)) != nil else { return }
        inbox.add(d)
        Task { @MainActor in self.arrived?() }
    }
}
