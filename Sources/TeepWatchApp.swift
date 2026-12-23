import SwiftUI
import WatchKit

@MainActor
final class Store: ObservableObject {
    @Published var session: Session { didSet { save() } }
    @Published var saved = false
    private let key = "session"
    private let keep: Bool

    init() {
        let now = Date()
        let env = ProcessInfo.processInfo.environment
        if let screen = env["TEEP_SCREEN"] {
            keep = false
            session = Store.staged(screen, now: now)
            return
        }
        keep = true
        if let d = UserDefaults.standard.data(forKey: key),
           let s = try? JSONDecoder().decode(Session.self, from: d),
           Calendar.current.isDate(s.started, inSameDayAs: now) {
            session = s
        } else {
            session = Session(plan: Session.sample, started: now)
        }
    }

    private func save() {
        guard keep, let d = try? JSONEncoder().encode(session) else { return }
        UserDefaults.standard.set(d, forKey: key)
    }

    func finishSet() {
        session.finishSet(now: Date())
        WKInterfaceDevice.current().play(session.finished ? .success : .click)
    }

    func restOver() {
        guard session.restUntil != nil else { return }
        session.endRest()
        WKInterfaceDevice.current().play(.notification)
    }

    /// Puts the app on one screen, for the pictures.
    static func staged(_ screen: String, now: Date) -> Session {
        var s = Session(plan: Session.sample, started: now.addingTimeInterval(-44 * 60))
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
        case "done": sets(12)
        default: s.started = now
        }
        return s
    }
}

@main
struct TeepWatchApp: App {
    @StateObject private var store = Store()

    var body: some Scene {
        WindowGroup {
            NavigationStack { MainView() }
                .environmentObject(store)
                .environment(\.layoutDirection, .rightToLeft)
                .environment(\.locale, Locale(identifier: "he"))
        }
    }
}

struct MainView: View {
    @EnvironmentObject var store: Store

    var body: some View {
        Group {
            if store.session.finished { DoneView() }
            else if store.session.restUntil != nil { RestView() }
            else { SetView() }
        }
        .padding(.bottom, 7)
        .ignoresSafeArea(.container, edges: .bottom)
        .navigationBarTitleDisplayMode(.inline)
        .foregroundStyle(Color.paper)
        .containerBackground(Color.ink, for: .navigation)
    }
}
