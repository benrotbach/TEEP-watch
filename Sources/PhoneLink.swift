import Foundation
import WatchConnectivity

/// The watch's side of the talk with the iPhone: today's plan comes in, finished workouts go out.
final class PhoneLink: NSObject, WCSessionDelegate {
    private let out = Outbox(key: "outbox")
    private var got: (@MainActor (DayPlan) -> Void)?

    func start(_ got: @escaping @MainActor (DayPlan) -> Void) {
        self.got = got
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    /// Kept on the watch until the system says that it has reached the phone.
    func send(_ r: WorkoutResult) {
        let e = JSONEncoder()
        e.outputFormatting = .sortedKeys
        guard let d = try? e.encode(r) else { return }
        out.add(d)
        flush()
    }

    private func flush() {
        let s = WCSession.default
        guard s.activationState == .activated else { return }
        let onTheWay = s.outstandingUserInfoTransfers.compactMap { $0.userInfo["workout"] as? Data }
        for d in out.all where !onTheWay.contains(d) { s.transferUserInfo(["workout": d]) }
    }

    private func read(_ context: [String: Any]) {
        guard let d = context["plan"] as? Data, let p = DayPlan.read(d) else { return }
        Task { @MainActor in self.got?(p) }
    }

    func session(_ s: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        read(s.receivedApplicationContext)
        flush()
    }
    func session(_ s: WCSession, didReceiveApplicationContext context: [String: Any]) { read(context) }
    func session(_ s: WCSession, didFinish t: WCSessionUserInfoTransfer, error: Error?) {
        if error == nil, let d = t.userInfo["workout"] as? Data { out.remove(d) }
    }
}
