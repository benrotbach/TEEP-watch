import SwiftUI
import WebKit

/// TEEP on the iPhone: the site itself, and a link to the watch.
@main
struct TeepApp: App {
    @StateObject private var page = Page()
    @ObservedObject private var desk = LiveDesk.shared
    @Environment(\.scenePhase) private var phase

    @ObservedObject private var strava = Strava.shared

    init() {
        // at every launch, also in the background: this is how the watch says that a workout began
        LockScreen.shared.listen()
        #if DEBUG
        if let how = ProcessInfo.processInfo.environment["TEEP_PLAN"] { WatchLink.shared.tryPlan(how) }
        #endif
        WatchLink.shared.start()
    }

    var body: some Scene {
        WindowGroup {
            ZStack {
                Color(red: 13 / 255, green: 12 / 255, blue: 10 / 255).ignoresSafeArea()
                VStack(spacing: 0) {
                    if desk.live != nil, desk.small { LiveBar() }
                    WebPage(view: page.view)
                }
                if page.failed {
                    VStack(spacing: 16) {
                        Text("אין חיבור לרשת").font(.title2.bold())
                        Button("לנסות שוב") { page.load() }
                            .font(.headline).foregroundStyle(.black).padding(.horizontal, 28).padding(.vertical, 14)
                            .background(Color(red: 215 / 255, green: 1, blue: 46 / 255))
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(red: 13 / 255, green: 12 / 255, blue: 10 / 255))
                }
                if let l = desk.live, !desk.small { LiveView(l: l) }
            }
            .environmentObject(desk)
            .sheet(isPresented: $strava.open) { StravaView().environmentObject(strava) }
            .environment(\.layoutDirection, .rightToLeft)
            .onChange(of: phase) { _, p in
                if p == .active { WatchLink.shared.wake(); page.refresh(); strava.flush() }
                desk.look(p == .active)
            }
            #if DEBUG
            .overlay { if ProcessInfo.processInfo.environment["TEEP_LIVE"] == "lock" { LockSheet() } }
            .onAppear { if (ProcessInfo.processInfo.environment["TEEP_LIVE"] ?? "").hasPrefix("strava") { strava.open = true } }
            .task { if ProcessInfo.processInfo.environment["TEEP_LIVE"] == "try" { await desk.tryOut() } }
            #endif
        }
    }
}

struct WebPage: UIViewRepresentable {
    let view: WKWebView
    func makeUIView(context: Context) -> WKWebView { view }
    func updateUIView(_ v: WKWebView, context: Context) {}
}

@MainActor
final class Page: NSObject, ObservableObject {
    static let host = "teepapp.com"
    @Published private(set) var failed = false
    let view: WKWebView
    private var busy = false
    private var waiting = false
    private let health = HealthReader()
    /// The page has a plan, so the numbers from Health have a use.
    private var hasPlan = false
    private var reading = false

    override init() {
        let c = WKWebViewConfiguration()
        // Only TEEP's own address, which is also what lets the page work with no network.
        c.limitsNavigationsToAppBoundDomains = true
        c.allowsInlineMediaPlayback = true
        view = WKWebView(frame: .zero, configuration: c)
        super.init()
        c.userContentController.add(self, name: "teep")
        c.userContentController.add(self, name: "teepStrava")
        view.navigationDelegate = self
        view.uiDelegate = self
        view.isOpaque = false
        view.backgroundColor = .clear
        view.allowsBackForwardNavigationGestures = true
        WatchLink.shared.arrived = { [weak self] in self?.deliver() }
        load()
    }

    func load() {
        failed = false
        view.load(URLRequest(url: URL(string: "https://\(Page.host)/")!))
    }

    /// Back in front: the plan goes to the watch again, and waiting workouts go to the page.
    func refresh() {
        view.evaluateJavaScript("window.teepWatchOut&&window.teepWatchOut();0")
        deliver()
        giveHealth()
    }

    /// The page only fills in what is still empty, so what the person typed always stays. A run it already has is not added again.
    private func giveHealth() {
        guard hasPlan, !reading else { return }
        reading = true
        Task {
            defer { reading = false }
            guard await health.ask() else { return }
            if let m = await health.read() { await hand(m, to: "teepMorningIn") }
            let r = await health.runs()
            if !r.runs.isEmpty { await hand(r, to: "teepRunsIn") }
        }
    }

    private func hand(_ m: some Encodable, to door: String) async {
        guard view.url?.host == Page.host, let d = try? JSONEncoder().encode(m), let text = String(data: d, encoding: .utf8) else { return }
        _ = try? await view.callAsyncJavaScript("return window[door]?window[door](JSON.parse(text)):'later'", arguments: ["text": text, "door": door], contentWorld: .page)
    }

    /// A workout leaves the phone's inbox only after the page has answered.
    func deliver() {
        guard !busy, view.url?.host == Page.host else { return }
        busy = true
        Task {
            defer { busy = false }
            for d in WatchLink.shared.inbox.all {
                guard let text = String(data: d, encoding: .utf8) else { WatchLink.shared.inbox.remove(d); continue }
                let answer = try? await view.callAsyncJavaScript(
                    "return window.teepWatchIn?window.teepWatchIn(JSON.parse(text)):'later'", arguments: ["text": text], contentWorld: .page)
                if let a = answer as? String, a == "ok" || a == "bad" { WatchLink.shared.inbox.remove(d) } else { again(); return }
            }
        }
    }

    /// The page was not ready, for example because its own workout screen is open. It is asked again until it takes the workout.
    private func again() {
        guard !waiting else { return }
        waiting = true
        Task {
            try? await Task.sleep(for: .seconds(3))
            waiting = false
            if UIApplication.shared.applicationState == .active { deliver() }
        }
    }
}

extension Page: WKScriptMessageHandler {
    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) {
        let from = m.frameInfo.securityOrigin
        guard m.frameInfo.isMainFrame, from.host == Page.host, from.protocol == "https" else { return }
        // the page can only open the screen. It never sees the keys
        if m.name == "teepStrava" { Strava.shared.open = true; return }
        guard let d = (m.body as? String)?.data(using: .utf8), DayPlan.read(d) != nil else { return }
        WatchLink.shared.send(plan: d)
        deliver()
        if !hasPlan { hasPlan = true; giveHealth() }
    }
}

extension Page: WKNavigationDelegate, WKUIDelegate {
    func webView(_ v: WKWebView, decidePolicyFor a: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let u = a.request.url else { return .cancel }
        if u.host == Page.host && u.scheme == "https" { return .allow }
        if u.scheme == "about" || u.scheme == "blob" { return .allow }
        if a.navigationType == .linkActivated, ["https", "mailto"].contains(u.scheme) { await UIApplication.shared.open(u) }
        return .cancel
    }
    /// Links that ask for a new window: TEEP's own pages open here, the rest in Safari.
    func webView(_ v: WKWebView, createWebViewWith c: WKWebViewConfiguration, for a: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        guard let u = a.request.url else { return nil }
        if u.host == Page.host { v.load(a.request) } else if u.scheme == "https" { UIApplication.shared.open(u) }
        return nil
    }
    func webView(_ v: WKWebView, didFinish n: WKNavigation!) {
        failed = false
        refresh()
        #if DEBUG
        probe()
        #endif
    }
    #if DEBUG
    /// For the check on the simulator: does the live page answer when a workout is handed to it? An empty one has to be refused with "bad".
    private func probe() {
        Task {
            var said: String
            do {
                let a = try await view.callAsyncJavaScript(
                    "return window.teepWatchIn?window.teepWatchIn(JSON.parse(text)):'no door'", arguments: ["text": "{}"], contentWorld: .page)
                said = a as? String ?? "no answer"
            } catch { said = "error: \(error)" }
            try? said.write(to: URL.documentsDirectory.appending(path: "probe.txt"), atomically: true, encoding: .utf8)
        }
    }
    #endif
    func webView(_ v: WKWebView, didFailProvisionalNavigation n: WKNavigation!, withError e: Error) {
        if (e as NSError).code != NSURLErrorCancelled { failed = true }
    }
    func webViewWebContentProcessDidTerminate(_ v: WKWebView) { v.reload() }
}
