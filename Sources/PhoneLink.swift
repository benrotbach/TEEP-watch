import Foundation
import WatchConnectivity

/// The watch's side of the talk with the iPhone: today's plan comes in, finished workouts go out.
final class PhoneLink: NSObject, WCSessionDelegate {
    private let out = Outbox(key: "outbox")
    private var got: (@MainActor (DayPlan) -> Void)?
    private var asked: (@MainActor (LiveCommand) -> Live?)?

    func start(asked: @escaping @MainActor (LiveCommand) -> Live?, _ got: @escaping @MainActor (DayPlan) -> Void) {
        self.got = got
        self.asked = asked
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

    /// The workout as it is now. Nothing is kept when the iPhone cannot be reached.
    /// A message also wakes TEEP on the iPhone when it is in the background.
    @discardableResult func show(_ l: Live?) -> Bool {
        let s = WCSession.default
        guard s.activationState == .activated, s.isReachable else { return false }
        s.sendMessage(PhoneLink.pack(l), replyHandler: nil, errorHandler: { _ in })
        return true
    }

    /// No data = there is no workout now.
    private static func pack(_ l: Live?) -> [String: Any] { ["live": l.flatMap { try? JSONEncoder().encode($0) } ?? Data()] }

    /// Asks the iPhone for the plan. This also wakes TEEP there, so it does not have to be opened.
    func askPlan() {
        guard WCSession.isSupported() else { return }
        let s = WCSession.default
        // a link that did not open is opened again, and then the plan is asked for
        guard s.activationState == .activated else { s.activate(); return }
        flush()
        guard s.isReachable else { return }
        s.sendMessage(["want": "plan"], replyHandler: { [weak self] in self?.read($0) }, errorHandler: { _ in })
    }
    func sessionReachabilityDidChange(_ s: WCSession) { askPlan() }

    func session(_ s: WCSession, didReceiveMessage m: [String: Any], replyHandler: @escaping ([String: Any]) -> Void) {
        if m["plan"] != nil { read(m); replyHandler([:]); return }
        guard let d = m["do"] as? Data, d.count < 4000, let c = try? JSONDecoder().decode(LiveCommand.self, from: d) else { replyHandler([:]); return }
        Task { @MainActor in replyHandler(PhoneLink.pack(self.asked?(c))) }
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
        askPlan()
    }
    func session(_ s: WCSession, didReceiveApplicationContext context: [String: Any]) { read(context) }
    func session(_ s: WCSession, didFinish t: WCSessionUserInfoTransfer, error: Error?) {
        if error == nil, let d = t.userInfo["workout"] as? Data { out.remove(d) }
    }
}
