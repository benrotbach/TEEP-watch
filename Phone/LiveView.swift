import SwiftUI

/// The workout that runs on the watch, as the iPhone knows it. The watch leads: a press here is sent there, and its answer is shown.
@MainActor
final class LiveDesk: ObservableObject {
    static let shared = LiveDesk()
    @Published private(set) var live: Live?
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
        l.reps = min(max(l.reps + up, 1), 100)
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
                    ask: screen.hasSuffix("ask") ? names[over ? 3 : 0].0 : nil, did: did, fresh: false, sets: over ? 12 : n, pulse: 118)
        small = screen == "small"
    }

    /// For the check with two simulators: when the watch shows its workout, one set is finished from here.
    func tryOut() async {
        for _ in 0..<90 where live == nil { try? await Task.sleep(for: .seconds(1)) }
        var said = "no workout: \(WatchLink.shared.state) front \(front)"
        if let l = live {
            said = "seen \(l.step)"
            turn(weight: 1)
            try? await Task.sleep(for: .seconds(3))
            press(.done)
            try? await Task.sleep(for: .seconds(4))
            said += ", after a set \(live?.step ?? "none") weight \(live?.did.last?.w ?? 0)"
            press(.pick, 2)
            try? await Task.sleep(for: .seconds(4))
            said += ", after a choice \(live?.step ?? "none")"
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
                    if l.over { over } else if let e = l.now { if l.rest != nil { rest(e, t.date) } else { set(e) } }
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
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
            #if DEBUG
            if ProcessInfo.processInfo.environment["TEEP_LIVE"] == "list" { listing = true }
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

    private var pulse: String { l.pulse > 0 ? "דופק \(l.pulse)" : "אין עדיין דופק" }
    private func kilos(_ w: Double) -> String { w == 0 ? "משקל גוף" : weightText(w) + " ק״ג" }

    @ViewBuilder private func set(_ e: Live.Ex) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                Text(e.n).font(.system(size: 32, weight: .heavy)).lineLimit(2).minimumScaleFactor(0.7)
                Text("סט \(e.d + 1) מתוך \(e.s) · \(pulse)").foregroundStyle(Color.dim)
            }
            numbers
            done
            if let n = l.next { Text("הבא: \(n.n)").padding(12).frame(maxWidth: .infinity, alignment: .leading).overlay(Rectangle().strokeBorder(Color.line, lineWidth: 1)) }
            Spacer(minLength: 0)
            other
            Button { desk.press(.done) } label: {
                Text(l.choosing ? "בוחרים משקל" : "סיימתי סט").font(.title3.weight(.heavy)).foregroundStyle(Color.ink)
                    .frame(maxWidth: .infinity, minHeight: 60).background(Color.lime).contentShape(Rectangle())
            }
            .buttonStyle(.plain).disabled(l.choosing).opacity(l.choosing ? 0.55 : 1)
        }
    }

    @ViewBuilder private func rest(_ e: Live.Ex, _ now: Date) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(spacing: 8) {
                Text("מנוחה").font(.title3.weight(.semibold))
                Text(clockText(l.left(now))).font(.system(size: 92, weight: .heavy)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Color.line
                        Color.lime.frame(width: g.size.width * (l.length > 0 ? min(1, l.left(now) / l.length) : 0))
                    }
                }
                .frame(height: 6)
                Text(pulse).foregroundStyle(Color.dim)
            }
            .frame(maxWidth: .infinity)
            if let a = l.ask { effort(a) }
            Text(l.fresh ? "הבא: \(e.n)" : "הבא: סט \(e.d + 1) מתוך \(e.s)").font(.headline)
            numbers
            Spacer(minLength: 0)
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
                ForEach(Array(l.did.enumerated()), id: \.offset) { i, d in Text("סט \(i + 1): \(kilos(d.w)), \(d.r) חזרות ✓").foregroundStyle(Color.dim) }
            }
        }
    }

    private var numbers: some View {
        HStack(spacing: 10) {
            box(l.choosing ? "?" : l.weight == 0 ? "—" : weightText(l.weight), l.weight == 0 && !l.choosing ? "משקל גוף" : "ק״ג", "משקל") { desk.turn(weight: $0) }
            box(String(l.reps), "חזרות", "חזרות") { desk.turn(reps: $0) }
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
            Text("\(name): כמה חזרות עוד יכולת?").font(.headline)
            HStack(spacing: 10) {
                ForEach([(0, "0"), (1, "\u{2066}1–2\u{2069}"), (3, "\u{2066}3+\u{2069}")], id: \.0) { v, t in plain(t) { desk.press(.effort, v) } }
            }
        }
    }

    private var other: some View { plain("לבחור תרגיל אחר") { listing = true } }

    private func plain(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.headline).frame(maxWidth: .infinity, minHeight: 52)
                .overlay(Rectangle().strokeBorder(Color.dim, lineWidth: 1)).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// Reads the desk and not a copy, because the workout goes on under the list.
    private var list: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text(l.rest == nil ? "מה עכשיו?" : "מה אחרי המנוחה?").font(.title2.weight(.heavy)).padding(.vertical, 10)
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
            }
            .padding(20)
        }
        .foregroundStyle(Color.paper)
        .background(Color.ink.ignoresSafeArea())
        .environment(\.layoutDirection, .rightToLeft)
    }
}
