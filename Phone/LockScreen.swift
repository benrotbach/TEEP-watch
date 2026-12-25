import ActivityKit
import HealthKit
import SwiftUI

/// Keeps the card on the locked screen in step with the workout on the watch.
@MainActor
final class LockScreen: NSObject {
    static let shared = LockScreen()
    private let health = HKHealthStore()
    /// The workout of the watch, as the system hands it over. It has to be held, or the link ends.
    private var mirrored: HKWorkoutSession?
    private var card: Activity<LockKind>?
    private var last: LockKind.ContentState?
    private var lastAt = Date.distantPast
    /// The workout whose card was closed. It does not come back.
    private var over = ""

    func listen() {
        // a card that was left from an earlier launch goes on
        card = Activity<LockKind>.activities.first { $0.activityState == .active || $0.activityState == .stale }
        guard HKHealthStore.isHealthDataAvailable() else { return }
        health.workoutSessionMirroringStartHandler = { s in
            Task { @MainActor in
                self.mirrored = s
                s.delegate = self
                // the system gives a few seconds to put up a card, and the first word from the watch may take longer
                self.begin(started: s.startDate ?? Date())
                LiveDesk.shared.peek()
            }
        }
    }

    private func begin(started: Date) {
        guard card == nil else { return }
        open(.init(mode: .begin, name: "אימון כוח", line: "האימון התחיל בשעון"), started)
    }

    private func open(_ s: LockKind.ContentState, _ started: Date) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        // Refused when the app is in the background and the watch did not wake it. It is tried again with the next word
        card = try? Activity.request(attributes: LockKind(started: started), content: content(s))
        if card != nil { last = s; lastAt = Date() }
    }

    /// With no word for a long time the system marks the card as old.
    private func content(_ s: LockKind.ContentState) -> ActivityContent<LockKind.ContentState> { .init(state: s, staleDate: Date().addingTimeInterval(30 * 60)) }

    func show(_ l: Live?) {
        guard let l else { close(after: 0); return }
        guard l.id != over else { return }
        let s = LockScreen.state(l)
        if l.over {
            if card != nil { last = s; close(after: 10 * 60) }
            over = l.id
            return
        }
        guard let card else { open(s, l.started); return }
        guard s != last else { return }
        // the pulse alone is not worth a word every second
        if var old = last {
            old.pulse = s.pulse
            old.zone = s.zone
            if old == s, Date().timeIntervalSince(lastAt) < 15 { return }
        }
        last = s
        lastAt = Date()
        Task { await card.update(content(s)) }
    }

    private func close(after seconds: Double) {
        guard let card else { return }
        self.card = nil
        let s = last
        last = nil
        Task { await card.end(s.map(content), dismissalPolicy: seconds > 0 ? .after(Date().addingTimeInterval(seconds)) : .immediate) }
    }

    static func state(_ l: Live) -> LockKind.ContentState {
        guard let e = l.now else { return .init(mode: .over, name: "האימון הסתיים", line: "\(l.sets) סטים") }
        let load = l.choosing ? "בוחרים משקל" : l.weight == 0 ? "משקל גוף" : weightText(l.weight) + " ק״ג"
        var s = LockKind.ContentState(mode: .set, name: e.n, line: "סט \(e.d + 1) מתוך \(e.s) · \(load) · \(amountText(l.reps, e.t == 1))", pulse: l.pulse, zone: l.z)
        if let r = l.rest {
            s.mode = .rest
            s.from = r.addingTimeInterval(-max(1, l.length))
            s.until = r
        } else if let h = l.hold {
            s.mode = .hold
            s.from = h
            s.until = h.addingTimeInterval(Double(l.reps))
        }
        return s
    }
}

extension LockScreen: HKWorkoutSessionDelegate {
    nonisolated func workoutSession(_ s: HKWorkoutSession, didChangeTo to: HKWorkoutSessionState, from: HKWorkoutSessionState, date: Date) {
        guard to == .ended else { return }
        Task { @MainActor in
            self.mirrored = nil
            // the last word from the watch may still be on its way
            try? await Task.sleep(for: .seconds(5))
            if self.mirrored == nil { self.close(after: 10 * 60) }
        }
    }
    nonisolated func workoutSession(_ s: HKWorkoutSession, didFailWithError error: Error) {}
}

#if DEBUG
/// The card in all its states, for the pictures.
struct LockSheet: View {
    var body: some View {
        let now = Date(), started = now.addingTimeInterval(-760)
        VStack(spacing: 14) {
            card(started, .init(mode: .begin, name: "אימון כוח", line: "האימון התחיל בשעון"))
            card(started, .init(mode: .set, name: "לחיצת חזה במכונה", line: "סט 2 מתוך 3 · 60 ק״ג · 10 חזרות", pulse: 118, zone: 2))
            card(started, .init(mode: .rest, name: "חתירה בכבל בישיבה", line: "סט 1 מתוך 3 · 50 ק״ג · 10 חזרות", from: now.addingTimeInterval(-20), until: now.addingTimeInterval(70), pulse: 141, zone: 4))
            card(started, .init(mode: .hold, name: "פלאנק צידי עם משקולות", line: "סט 1 מתוך 3 · 10 ק״ג · 40 שניות", from: now, until: now.addingTimeInterval(40), pulse: 131, zone: 3))
            card(started, .init(mode: .over, name: "האימון הסתיים", line: "12 סטים"))
        }
        .padding(12).frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.gray)
    }
    private func card(_ d: Date, _ s: LockKind.ContentState) -> some View { LockCard(started: d, s: s).background(LockCard.ink, in: RoundedRectangle(cornerRadius: 22)) }
}
#endif
