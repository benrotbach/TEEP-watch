import SwiftUI
import WatchKit

@MainActor
final class Store: ObservableObject {
    static let shared = Store()

    @Published var session: Session { didSet { save(); report() } }
    /// What TEEP on the phone said last, if it is about today.
    @Published private(set) var plan: DayPlan?
    private let link = PhoneLink()
    @Published var saved = false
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
        if let d = UserDefaults.standard.data(forKey: "plan") { plan = DayPlan.read(d) }
        refresh()
        link.start { [weak self] in self?.receive($0) }
        if session.begun && !session.finished { measure() }
    }

    private func save() {
        guard keep, let d = try? JSONEncoder().encode(session) else { return }
        UserDefaults.standard.set(d, forKey: key)
    }

    private func receive(_ p: DayPlan) {
        plan = p
        if let d = try? JSONEncoder().encode(p) { UserDefaults.standard.set(d, forKey: "plan") }
        refresh()
    }

    /// Puts today's workout on the screen. A workout that is going on is never touched.
    func refresh(now: Date = Date()) {
        guard keep else { return }
        let today = dayText(now)
        if session.begun {
            let last = session.logs.last?.at ?? session.started
            let over = session.finished || now.timeIntervalSince(last) > 3 * 3600
            guard over, dayText(session.started) != today else { return }
            if !session.sent, let r = session.result { link.send(r) }
            Task { await meter.stop(keep: true) }
            saved = false
        }
        if plan?.day != today { plan = nil }
        let next = plan.map { Session($0, started: now) } ?? Session(plan: [], started: now)
        if session.begun || session.plan != next.plan || session.day != next.day || session.rest != next.rest { session = next }
    }

    /// A finished workout goes to TEEP by itself, right after the last question.
    private func report() {
        guard keep, session.begun, session.finished, session.asking == nil, !session.sent, let r = session.result else { return }
        link.send(r)
        session.sent = true
    }

    var canBegin: Bool { !session.begun && !session.plan.isEmpty && plan?.done != true }

    private func measure() {
        let from = session.started
        Task { await meter.start(at: from) }
    }

    func begin() {
        guard canBegin else { return }
        session.begin(now: Date())
        WKInterfaceDevice.current().play(.start)
        measure()
    }

    /// Ends early. With no set done there is nothing to keep, and the start screen comes back.
    func endNow() {
        let any = !session.logs.isEmpty
        if any { session.endNow() } else {
            var again = Session(plan: session.plan, started: Date())
            again.day = session.day
            again.rest = session.rest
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

    /// One press of the action button: start, finish the set, or end the rest.
    func forward() {
        if !session.begun { begin() }
        else if session.restUntil != nil { session.endRest() }
        else if !session.finished { finishSet() }
    }

    func restOver() {
        guard session.restUntil != nil else { return }
        session.endRest()
        WKInterfaceDevice.current().play(.notification)
    }

    /// Puts the app on one screen, for the pictures.
    static func staged(_ screen: String, now: Date) -> Session {
        var s = Session(plan: Session.sample, started: now.addingTimeInterval(-44 * 60))
        s.begun = screen != "start" && screen != "none"
        if screen == "none" { return Session(plan: [], started: now) }
        if screen == "choose" {
            s = Session(plan: [Exercise(name: "סקוואט במכונת סמית", weight: 0, reps: 8, sets: 3, choose: true)], started: s.started)
            s.begun = true
        }
        func sets(_ n: Int) { for _ in 0..<n { s.finishSet(now: now); s.endRest() } }
        switch screen {
        case "set": sets(1)
        case "rest":
            sets(1)
            s.finishSet(now: now)
            s.restUntil = now.addingTimeInterval(68)
        case "next":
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
                .onChange(of: phase) { _, p in if p == .active { store.refresh() } }
        }
    }
}

struct MainView: View {
    @EnvironmentObject var store: Store
    @State private var asking = false

    private var title: String {
        let s = store.session
        if !s.begun { return "היום" }
        if s.finished { return "סיום" }
        return s.restUntil != nil ? "מנוחה" : "סט \(s.setsDone + 1) מתוך \(s.exercise?.sets ?? 0)"
    }

    var body: some View {
        // The height is given, so a full screen reaches the bottom edge just like a half empty one.
        GeometryReader { g in
            ZStack {
                if !store.session.begun { StartView() }
                else if store.session.finished && store.session.asking != nil { AskView() }
                else if store.session.finished { DoneView() }
                else if store.session.restUntil != nil { RestView() }
                else { SetView() }
            }
            .frame(width: g.size.width, height: g.size.height + g.safeAreaInsets.bottom - 7)
        }
        .sheet(isPresented: $asking) { StopView() }
        .font(.system(size: 15, weight: .semibold))
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                if store.session.begun && !store.session.finished {
                    Button { asking = true } label: {
                        HStack(spacing: 5) {
                            Text(title)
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
