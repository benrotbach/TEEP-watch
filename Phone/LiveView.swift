import SwiftUI

/// The workout that runs on the watch, as the iPhone knows it. The watch leads: a press here is sent there, and its answer is shown.
@MainActor
final class LiveDesk: ObservableObject {
    static let shared = LiveDesk()
    @Published private(set) var live: Live? { didSet { if !staged { LockScreen.shared.show(live) } } }
    /// The last word from the watch.
    @Published private(set) var heard = Date.distantPast
    @Published var small = false
    /// Presses the watch has not answered yet.
    private var waiting = 0
    private var closed = ""
    private var front = false
    private var beat: Task<Void, Never>?
    private let staged: Bool

    init() {
        #if DEBUG
        let screen = ProcessInfo.processInfo.environment["TEEP_LIVE"]
        staged = screen != nil && screen != "try"
        if let screen, staged { stage(screen) }
        #else
        staged = false
        #endif
    }

    /// While the app is in front it asks the watch every few seconds. The watch sends every change in between by itself.
    func look(_ on: Bool) {
        front = on
        beat?.cancel()
        guard on, !staged else { return }
        beat = Task { [weak self] in
            while !Task.isCancelled {
                self?.ask(LiveCommand(act: .look))
                try? await Task.sleep(for: .seconds(8))
            }
        }
    }

    func near() { if front, !staged { ask(LiveCommand(act: .look)) } }
    /// The watch has just begun a workout and woke the app in the background.
    func peek() { if !staged { ask(LiveCommand(act: .look)) } }

    /// Exercises that can be added, from the plan that the page sent.
    var known: [DayPlan.Item] { WatchLink.shared.day?.names ?? [] }
    var catalog: DayPlan.Catalog? {
        #if DEBUG
        if staged { return .init(r: 10, s: 3, l: [.init(g: "חזה", n: ["פרפר במכונה", "שכיבות סמיכה*"]), .init(g: "גב", n: ["מתח*"]), .init(g: "בטן וליבה", n: ["פלאנק~*", "כפיפות בטן בכבל"])]) }
        #endif
        return WatchLink.shared.day?.cat
    }
    func add(_ x: DayPlan.Item) {
        guard let l = live else { return }
        ask(LiveCommand(act: .add, id: l.id, step: l.step, item: x))
    }

    func swap(_ name: String) {
        guard let l = live else { return }
        ask(LiveCommand(act: .swap, id: l.id, step: l.step, name: name))
    }

    private func ask(_ c: LiveCommand) {
        let press = c.act != .look
        if press { waiting += 1 }
        WatchLink.shared.ask(c) { [weak self] ok, l in
            guard let self else { return }
            if press { self.waiting -= 1 }
            if ok { self.take(l) }
        }
    }

    func take(_ l: Live?) {
        heard = Date()
        guard let l else { if waiting == 0 { live = nil; small = false }; return }
        guard l.id != closed else { return }
        if let old = live, old.id == l.id {
            guard l.at >= old.at else { return }
            var new = l
            // quick presses on plus and minus: the number under the finger does not jump back
            if waiting > 0, old.step == l.step { new.weight = old.weight; new.reps = old.reps; new.choosing = old.choosing }
            live = new
        } else if !l.over {
            small = false
            live = l
        }
    }

    func press(_ act: LiveCommand.Act, _ value: Int? = nil) {
        guard let l = live else { return }
        ask(LiveCommand(act: act, id: l.id, step: l.step, value: value,
                        weight: act == .done && !l.choosing ? l.weight : nil, reps: act == .done ? l.reps : nil))
    }

    func turn(weight up: Int) {
        guard var l = live else { return }
        let all = Ladder.all, i = Ladder.rung(l.weight)
        // from a weight between two steps, the first press goes to the nearest step on that side
        let to = up > 0 ? (all[i] > l.weight ? i : i + 1) : (all[i] < l.weight ? i : i - 1)
        l.weight = all[min(max(to, 0), all.count - 1)]
        l.choosing = false
        live = l
        ask(LiveCommand(act: .numbers, id: l.id, step: l.step, weight: l.weight))
    }

    func turn(reps up: Int) {
        guard var l = live else { return }
        if l.now?.t == 1 { l.reps = min(max((up > 0 ? l.reps / 5 + 1 : (l.reps + 4) / 5 - 1) * 5, 5), 900) } else { l.reps = min(max(l.reps + up, 1), 100) }
        live = l
        ask(LiveCommand(act: .numbers, id: l.id, step: l.step, reps: l.reps))
    }

    func close() {
        closed = live?.id ?? ""
        live = nil
    }

    #if DEBUG
    /// Invented screens, for the pictures.
    private func stage(_ screen: String) {
        if screen.hasPrefix("hold") || screen == "zones" {
            heard = Date.distantFuture
            live = Live(id: "x", at: Date(), step: "", started: Date().addingTimeInterval(-760),
                        ex: [.init(n: "פלאנק צידי עם משקולות", d: 1, s: 3, w: 10, t: 1), .init(n: "חתירה בכבל בישיבה", d: 0, s: 3, w: 50)], index: 0, weight: 10, reps: 40, choosing: false,
                        rest: nil, length: 90, ask: nil, did: [.init(w: 10, r: 40, t: 1)], fresh: false, sets: 1, pulse: 131, z: 3,
                        hold: screen == "holding" ? Date().addingTimeInterval(-9) : nil, change: "פלאנק צידי עם משקולות", drop: true)
            return
        }
        if screen.hasPrefix("warm") || screen.hasPrefix("super") {
            let warm = screen.hasPrefix("warm"), second = screen == "super2", rest = screen.hasSuffix("rest"), a = "לחיצת חזה במכונה", b = "חתירה בכבל בישיבה"
            let one = !warm && (second || rest) ? 1 : 0
            heard = Date.distantFuture
            live = Live(id: "x", at: Date(), step: "", started: Date().addingTimeInterval(-300),
                        ex: [.init(n: a, d: one, s: 3, w: 60), .init(n: b, d: rest ? one : 0, s: 3, w: 50), .init(n: "לחיצת כתפיים במכונה", d: 0, s: 3, w: 30)], index: second ? 1 : 0,
                        weight: warm ? (rest ? 45 : 30) : second ? 50 : 60, reps: warm ? (rest ? 5 : 8) : 10, choosing: false,
                        rest: rest ? Date().addingTimeInterval(warm ? 40 : 80) : nil, length: warm ? 45 : 90, ask: nil,
                        did: !warm && rest ? [.init(w: 60, r: 10)] : [], fresh: !warm && rest, sets: rest ? 2 * one : one, pulse: 118, z: 2, change: second ? b : a, drop: true,
                        wm: warm ? 1 : nil, at2: warm ? "חימום \(rest ? 2 : 1) מתוך 2" : "סיבוב \(rest ? 2 : 1) מתוך 3", then: warm || second ? nil : b, two: warm ? nil : 1,
                        rn: warm ? "מנוחה קצרה" : "מנוחה")
            return
        }
        let names = [("לחיצת חזה במכונה", 60.0), ("חתירה בכבל בישיבה", 50), ("לחיצת כתפיים במכונה", 30), ("פשיטת מרפקים בכבל", 20)]
        let over = screen.hasPrefix("over"), rest = screen == "rest" || screen == "ask"
        let n = over ? 3 : rest ? 2 : 1
        var ex: [Live.Ex] = []
        for (i, name) in names.enumerated() {
            let full = over || (i == 2 && screen == "list")
            ex.append(Live.Ex(n: name.0, d: i == 0 ? n : full ? 3 : 0, s: 3, w: name.1))
        }
        let did = Array(repeating: Live.Done(w: 60, r: 10), count: over ? 0 : n)
        heard = screen == "lost" ? Date().addingTimeInterval(-60) : Date.distantFuture
        live = Live(id: "x", at: Date(), step: "", started: Date().addingTimeInterval(-760),
                    ex: ex, index: over ? 4 : 0, weight: 60, reps: 10, choosing: false, rest: rest ? Date().addingTimeInterval(58) : nil, length: 90,
                    ask: screen.hasSuffix("ask") ? names[over ? 3 : 0].0 : nil, did: did, fresh: false, sets: over ? 12 : n, pulse: 118, z: 2, change: names[0].0, drop: true,
                    eq: over ? nil : [.init(n: "לחיצת חזה עם מוט", w: 50), .init(n: "לחיצת חזה עם משקולות יד", w: nil), .init(n: "שכיבות סמיכה", w: 0)])
        small = screen == "small"
    }

    /// For the check with two simulators: when the watch shows its workout, one set is finished from here.
    /// A slow Mac answers late, so the check waits for the answer and not for a fixed time.
    private func until(_ done: () -> Bool) async {
        for _ in 0..<300 where !done() { try? await Task.sleep(for: .milliseconds(500)) }
    }
    func tryOut() async {
        for _ in 0..<200 where live == nil { try? await Task.sleep(for: .seconds(1)) }
        var said = "no workout: \(WatchLink.shared.state) front \(front)"
        if let l = live {
            // there and back on other equipment, and then as if nothing happened
            said = "seen \(l.step)"
            swap("לחיצת חזה עם מוט")
            await until { self.live?.now?.n == "לחיצת חזה עם מוט" }
            said += ", other equipment \(live?.weight ?? 0) \(live?.eq?.first?.u ?? 0)"
            swap("לחיצת חזה במכונה")
            await until { self.live?.now?.n == "לחיצת חזה במכונה" }
            turn(weight: 1)
            await until { self.waiting == 0 }
            press(.done)
            await until { self.live?.step == "2.0.1.s2" }
            said += ", after a set \(live?.step ?? "none") weight \(live?.did.last?.w ?? 0)"
            press(.pick, 2)
            await until { self.live?.index == 2 }
            said += ", after a choice \(live?.step ?? "none")"
            press(.skip)
            await until { self.live?.rest == nil }
            add(.init(n: "פלאנק צידי עם משקולות", w: 10, r: 30, s: 2, t: 1))
            await until { self.live?.now?.t == 1 }
            press(.plus)
            await until { self.live?.now?.s == 3 }
            said += ", added \(live?.now?.t ?? 0) \(live?.now?.s ?? 0) of \(live?.ex.count ?? 0)"
            press(.hold)
            await until { self.live?.hold != nil }
            said += ", holding \(live?.hold != nil)"
            try? await Task.sleep(for: .seconds(8))
            press(.done)
            await until { self.live?.did.last?.t == 1 }
            said += ", held \(live?.did.last?.t == 1 && (1..<30).contains(live?.did.last?.r ?? 0))"
        }
        try? said.write(to: URL.documentsDirectory.appending(path: "live.txt"), atomically: true, encoding: .utf8)
    }
    #endif
}

private extension Color {
    static let ink = Color(red: 13 / 255, green: 12 / 255, blue: 10 / 255)
    static let paper = Color(red: 239 / 255, green: 235 / 255, blue: 224 / 255)
    static let lime = Color(red: 215 / 255, green: 1, blue: 46 / 255)
    static let dim = Color(red: 189 / 255, green: 184 / 255, blue: 171 / 255)
    static let line = Color(red: 87 / 255, green: 83 / 255, blue: 74 / 255)
}

/// A group of exercises that opens. The arrow of the system is almost black here.
struct Fold: DisclosureGroupStyle {
    func makeBody(configuration c: Configuration) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Button { withAnimation { c.isExpanded.toggle() } } label: {
                HStack {
                    c.label.font(.headline).foregroundStyle(Color.paper)
                    Spacer()
                    Image(systemName: c.isExpanded ? "chevron.up" : "chevron.down").font(.subheadline.weight(.semibold)).foregroundStyle(Color.dim)
                }
                .frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if c.isExpanded { c.content }
        }
    }
}

/// The line over the TEEP page while the live screen is put aside.
struct LiveBar: View {
    @EnvironmentObject var desk: LiveDesk
    var body: some View {
        Button { desk.small = false } label: {
            HStack {
                Image(systemName: "applewatch")
                Text("אימון חי מהשעון")
                Spacer()
                Text("לפתוח")
            }
            .font(.headline).foregroundStyle(Color.ink).padding(.horizontal, 16).frame(minHeight: 46).background(Color.lime)
        }
        .buttonStyle(.plain)
    }
}

struct LiveView: View {
    @EnvironmentObject var desk: LiveDesk
    let l: Live
    @State private var listing = false
    @State private var equipping = false
    @State private var adding = false
    @State private var typed = ""
    @State private var timed: Bool?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { t in
            let lost = t.date.timeIntervalSince(desk.heard) > 20
            VStack(alignment: .leading, spacing: 18) {
                top(t.date)
                if lost {
                    Text("אין כרגע קשר עם השעון. האימון ממשיך שם, והמסך יתעדכן כשהקשר יחזור.")
                        .font(.subheadline).padding(12).frame(maxWidth: .infinity, alignment: .leading)
                        .overlay(Rectangle().strokeBorder(Color.dim, lineWidth: 1))
                }
                Group {
                    if l.over { over } else if let e = l.now { if l.rest != nil { rest(e, t.date) } else if let h = l.hold { hold(e, h, t.date) } else { set(e) } }
                }
                .disabled(lost).opacity(lost ? 0.45 : 1)
            }
            .padding(20)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .foregroundStyle(Color.paper)
        .background(Color.ink.ignoresSafeArea())
        .environment(\.layoutDirection, .rightToLeft)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .sheet(isPresented: $listing) { list }
        .sheet(isPresented: $equipping) { equipment }
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
            #if DEBUG
            if ["list", "holdadd", "superlist"].contains(ProcessInfo.processInfo.environment["TEEP_LIVE"]) { listing = true }
            if ProcessInfo.processInfo.environment["TEEP_LIVE"] == "holdadd" { adding = true }
            if ProcessInfo.processInfo.environment["TEEP_LIVE"] == "equip" { equipping = true }
            #endif
        }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }

    private func top(_ now: Date) -> some View {
        HStack(spacing: 14) {
            Label("אימון חי מהשעון", systemImage: "applewatch").foregroundStyle(Color.dim)
            Spacer()
            if !l.over { Text(clockText(max(0, now.timeIntervalSince(l.started).rounded(.down)))).monospacedDigit().foregroundStyle(Color.dim) }
            Button { desk.small = true } label: { Image(systemName: "chevron.down").frame(width: 44, height: 44).contentShape(Rectangle()) }
                .accessibilityLabel("להקטין ולחזור ל־TEEP")
        }
        .font(.subheadline.weight(.semibold))
    }

    /// The number of the zone is always written, so the colour is never the only sign.
    private var pulse: Text {
        guard l.pulse > 0 else { return Text("אין עדיין דופק") }
        guard let z = l.z else { return Text("דופק \(l.pulse)") }
        return Text("דופק \(l.pulse) · ") + Text("אזור \(z)").bold().foregroundColor(LockCard.zoneColor(z))
    }
    private func kilos(_ w: Double) -> String { w == 0 ? "משקל גוף" : weightText(w) + " ק״ג" }

    @ViewBuilder private func set(_ e: Live.Ex) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                Text(e.n).font(.system(size: 32, weight: .heavy)).lineLimit(2).minimumScaleFactor(0.7)
                (Text(l.place + " · ") + pulse).foregroundStyle(Color.dim)
            }
            numbers
            done
            if let n = l.then ?? (l.two == 1 ? nil : l.next?.n) { Text(l.then == nil ? "הבא: \(n)" : "הבא, בלי מנוחה: \(n)").padding(12).frame(maxWidth: .infinity, alignment: .leading).overlay(Rectangle().strokeBorder(Color.line, lineWidth: 1)) }
            Spacer(minLength: 0)
            sets
            other
            if e.t == 1 { plain("עשיתי בלי הטיימר, לרשום") { desk.press(.done) }.disabled(l.choosing).opacity(l.choosing ? 0.55 : 1) }
            Button { desk.press(e.t == 1 ? .hold : .done) } label: {
                Text(l.choosing ? "בוחרים משקל" : e.t == 1 ? "להתחיל לספור" : l.wm == 1 ? "סיימתי חימום" : l.then != nil ? "סיימתי, הלאה" : l.place.hasPrefix("סיבוב") ? "סיימתי סיבוב" : "סיימתי סט").font(.title3.weight(.heavy)).foregroundStyle(Color.ink)
                    .frame(maxWidth: .infinity, minHeight: 60).background(Color.lime).contentShape(Rectangle())
            }
            .buttonStyle(.plain).disabled(l.choosing).opacity(l.choosing ? 0.55 : 1)
        }
    }

    /// The watch counts, and this is the same clock.
    @ViewBuilder private func hold(_ e: Live.Ex, _ from: Date, _ now: Date) -> some View {
        let past = now.timeIntervalSince(from)
        VStack(spacing: 18) {
            Text(past < 0 ? "מתכוננים" : "מחזיקים").font(.title3.weight(.heavy)).foregroundStyle(past < 0 ? Color.dim : Color.lime)
            Text(clockText(past < 0 ? -past : max(0, Double(l.reps) - past))).font(.system(size: 110, weight: .heavy)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
            Text(e.n).font(.title2.weight(.heavy)).multilineTextAlignment(.center)
            (Text(l.place + " · \(kilos(l.weight)) · ") + pulse).foregroundStyle(Color.dim)
            Spacer(minLength: 0)
            plain("ביטול") { desk.press(.cancel) }
            Button { desk.press(.done) } label: {
                Text("עצרתי, לרשום").font(.title3.weight(.heavy)).foregroundStyle(Color.ink).frame(maxWidth: .infinity, minHeight: 60).background(Color.lime).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity).padding(.top, 40)
    }

    /// One more set or one less, of the exercise that the watch means now: in the rest after the last set it is still the one that was done.
    @ViewBuilder private var sets: some View {
        if l.wm == 1 { plain("לדלג על החימום") { desk.press(.cool) } } else if let c = l.change {
            VStack(alignment: .leading, spacing: 6) {
                if c != l.now?.n { Text(c).font(.subheadline).foregroundStyle(Color.dim).lineLimit(1) }
                HStack(spacing: 10) {
                    plain("עוד סט") { desk.press(.plus) }
                    plain("סט פחות") { desk.press(.minus) }.disabled(l.drop != true).opacity(l.drop == true ? 1 : 0.4)
                }
            }
        }
    }

    @ViewBuilder private func rest(_ e: Live.Ex, _ now: Date) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(spacing: 8) {
                Text(l.rn ?? "מנוחה").font(.title3.weight(.semibold))
                Text(clockText(l.left(now))).font(.system(size: 92, weight: .heavy)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Color.line
                        Color.lime.frame(width: g.size.width * (l.length > 0 ? min(1, l.left(now) / l.length) : 0))
                    }
                }
                .frame(height: 6)
                pulse.foregroundStyle(Color.dim)
            }
            .frame(maxWidth: .infinity)
            if let a = l.ask { effort(a) }
            Text(l.two == 1 || l.wm == 1 ? "הבא: \(l.place) · \(e.n)" : l.fresh ? "הבא: \(e.n)" : "הבא: \(l.place)").font(.headline)
            numbers
            Spacer(minLength: 0)
            sets
            other
            HStack(spacing: 10) {
                plain("עוד 30 שנ׳") { desk.press(.more) }
                plain("דילוג") { desk.press(.skip) }
            }
        }
    }

    @ViewBuilder private var over: some View {
        VStack(spacing: 18) {
            Text("כל הכבוד").font(.system(size: 40, weight: .heavy))
            Text("\(l.sets) סטים. האימון עובר ליומן שלך ב־TEEP").foregroundStyle(Color.dim).multilineTextAlignment(.center)
            if let a = l.ask { effort(a) }
            Spacer(minLength: 0)
            plain("לסגור") { desk.close() }
        }
        .frame(maxWidth: .infinity).padding(.top, 60)
    }

    /// The sets of this exercise so far.
    @ViewBuilder private var done: some View {
        if !l.did.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(l.did.enumerated()), id: \.offset) { i, d in Text("סט \(i + 1): \(kilos(d.w)), \(amountText(d.r, d.t == 1)) ✓").foregroundStyle(Color.dim) }
            }
        }
    }

    private var numbers: some View {
        HStack(spacing: 10) {
            box(l.choosing ? "?" : l.weight == 0 ? "—" : weightText(l.weight), l.weight == 0 && !l.choosing ? "משקל גוף" : "ק״ג", "משקל") { desk.turn(weight: $0) }
            box(String(l.reps), l.now?.t == 1 ? "שניות" : "חזרות", l.now?.t == 1 ? "שניות" : "חזרות") { desk.turn(reps: $0) }
        }
    }

    private func box(_ value: String, _ unit: String, _ what: String, _ turn: @escaping (Int) -> Void) -> some View {
        VStack(spacing: 6) {
            Text(value).font(.system(size: 48, weight: .heavy)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
            Text(unit).foregroundStyle(Color.dim)
            HStack(spacing: 0) {
                sign("plus", "עוד \(what)") { turn(1) }
                sign("minus", "פחות \(what)") { turn(-1) }
            }
        }
        .padding(.top, 10).frame(maxWidth: .infinity)
        .overlay(Rectangle().strokeBorder(Color.line, lineWidth: 1))
    }

    private func sign(_ icon: String, _ name: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.title3.weight(.heavy)).frame(maxWidth: .infinity, minHeight: 50)
                .overlay(Rectangle().strokeBorder(Color.line, lineWidth: 1)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel(name)
    }

    private func effort(_ name: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("\(name): כמה \(l.askT == 1 ? "שניות" : "חזרות") עוד יכולת?").font(.headline)
            HStack(spacing: 10) {
                ForEach([(0, "0"), (1, l.askT == 1 ? "\u{2066}5–10\u{2069}" : "\u{2066}1–2\u{2069}"), (3, l.askT == 1 ? "\u{2066}15+\u{2069}" : "\u{2066}3+\u{2069}")], id: \.0) { v, t in plain(t) { desk.press(.effort, v) } }
            }
        }
    }

    @ViewBuilder private var other: some View {
        if l.eq == nil { plain("לבחור או להוסיף תרגיל") { listing = true } } else {
            HStack(spacing: 10) {
                plain("להחליף ציוד") { equipping = true }
                plain("תרגיל אחר") { listing = true }.accessibilityLabel("לבחור או להוסיף תרגיל")
            }
        }
    }

    /// The same exercise on other equipment, for the sets that are left.
    private var equipment: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text("להחליף ציוד").font(.title2.weight(.heavy)).padding(.top, 10)
                Text("במקום \(l.now?.n ?? ""), רק להיום. הסטים שכבר עשית נשארים.").foregroundStyle(Color.dim).padding(.bottom, 6)
                ForEach(Array((l.eq ?? []).enumerated()), id: \.offset) { _, x in
                    Button { desk.swap(x.n); equipping = false } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(x.n).font(.headline)
                            Text(x.u == 1 ? "חזרה לתרגיל הרגיל" : x.w.map { $0 == 0 ? "משקל גוף" : "פעם אחרונה \(kilos($0))" } ?? "בוחרים משקל").font(.subheadline).foregroundStyle(Color.dim)
                        }
                        .padding(12).frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
                        .overlay(Rectangle().strokeBorder(Color.dim, lineWidth: 1)).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                plain("חזרה") { equipping = false }.padding(.top, 8)
            }
            .padding(20)
        }
        .foregroundStyle(Color.paper)
        .background(Color.ink.ignoresSafeArea())
        .environment(\.layoutDirection, .rightToLeft)
    }

    private func plain(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.headline).frame(maxWidth: .infinity, minHeight: 52)
                .overlay(Rectangle().strokeBorder(Color.dim, lineWidth: 1)).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// An exercise that is not in the workout: by its name, or from the list by muscle.
    @ViewBuilder private var more: some View {
        let name = typed.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let list = desk.catalog?.l.flatMap { desk.catalog?.items($0) ?? [] } ?? []
        let all = desk.known + list.filter { x in !desk.known.contains { $0.n == x.n } }
        let held = timed ?? all.first { $0.n == name }.map { $0.t == 1 } ?? name.contains("פלאנק")
        Button { adding.toggle() } label: {
            Label("תרגיל שלא ברשימה", systemImage: adding ? "chevron.up" : "plus").font(.headline).foregroundStyle(Color.ink).frame(maxWidth: .infinity, minHeight: 52).background(Color.lime).contentShape(Rectangle())
        }
        .buttonStyle(.plain).padding(.top, 14)
        if adding {
            TextField("", text: $typed, prompt: Text("שם התרגיל").foregroundStyle(Color.dim)).font(.headline).submitLabel(.done).padding(12).frame(minHeight: 52)
                .overlay(Rectangle().strokeBorder(Color.dim, lineWidth: 1))
            if !name.isEmpty {
                ForEach(Array(all.filter { $0.n.contains(name) }.prefix(6).enumerated()), id: \.offset) { _, x in item(x) }
                HStack(spacing: 10) {
                    choice("חזרות", !held) { timed = false }
                    choice("זמן", held) { timed = true }
                }
                plain("להוסיף: \(name)") {
                    var x = all.first { $0.n == name } ?? .init(n: String(name.prefix(60)), w: held ? 0 : nil, r: 10, s: desk.catalog?.s ?? 3)
                    if x.t != (held ? 1 : nil) || x.r == 10 { x.t = held ? 1 : nil; if !all.contains(where: { $0 == x }) { x.r = held ? 30 : desk.catalog?.r ?? 10 } }
                    put(x)
                }
            } else {
                if !desk.known.isEmpty { DisclosureGroup("תרגילים שכבר עשית") { ForEach(Array(desk.known.enumerated()), id: \.offset) { _, x in item(x) } }.disclosureGroupStyle(Fold()) }
                ForEach(desk.catalog?.l ?? [], id: \.g) { g in
                    DisclosureGroup(g.g) { ForEach(Array((desk.catalog?.items(g) ?? []).enumerated()), id: \.offset) { _, x in item(desk.known.first { $0.n == x.n } ?? x) } }.disclosureGroupStyle(Fold())
                }
            }
        }
    }

    private func put(_ x: DayPlan.Item) {
        desk.add(x)
        typed = ""
        timed = nil
        adding = false
        listing = false
    }

    private func item(_ x: DayPlan.Item) -> some View {
        Button { put(x) } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(x.n).font(.headline)
                Text(amountText(x.r, x.t == 1) + " · " + (x.w.map(kilos) ?? "בוחרים משקל")).font(.subheadline).foregroundStyle(Color.dim)
            }
            .padding(12).frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
            .overlay(Rectangle().strokeBorder(Color.line, lineWidth: 1)).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func choice(_ title: String, _ on: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.headline).foregroundStyle(on ? Color.ink : Color.paper).frame(maxWidth: .infinity, minHeight: 48)
                .background(on ? Color.paper : Color.clear).overlay(Rectangle().strokeBorder(Color.dim, lineWidth: 1)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }

    /// Reads the desk and not a copy, because the workout goes on under the list.
    private var list: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text(l.rest == nil ? "מה עכשיו?" : "מה אחרי המנוחה?").font(.title2.weight(.heavy)).padding(.vertical, 10)
                if l.two == 1 { plain("להפריד את הסופר־סט") { desk.press(.split); listing = false } }
                ForEach(Array(l.ex.enumerated()), id: \.offset) { i, e in
                    let here = i == l.index, full = e.d >= e.s
                    Button { if !here { desk.press(.pick, i) }; listing = false } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(e.n).font(.headline)
                            Text("\(e.d) מתוך \(e.s) סטים" + (full ? " · בוצע ✓" : here ? " · עכשיו" : "")).foregroundStyle(Color.dim)
                        }
                        .padding(12).frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
                        .overlay(Rectangle().strokeBorder(here ? Color.lime : full ? Color.line : Color.dim, lineWidth: here ? 2 : 1)).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).disabled(full || l.over)
                }
                if !l.over { more }
            }
            .padding(20)
        }
        .foregroundStyle(Color.paper)
        .background(Color.ink.ignoresSafeArea())
        .environment(\.layoutDirection, .rightToLeft)
    }
}
