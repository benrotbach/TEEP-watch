import SwiftUI

extension Color {
    static let ink = Color(red: 13 / 255, green: 12 / 255, blue: 10 / 255)
    static let paper = Color(red: 239 / 255, green: 235 / 255, blue: 224 / 255)
    static let lime = Color(red: 215 / 255, green: 1, blue: 46 / 255)
    static let dim = Color(red: 189 / 255, green: 184 / 255, blue: 171 / 255)
    static let line = Color(red: 87 / 255, green: 83 / 255, blue: 74 / 255)
}

/// Square on top, round at the bottom, so it follows the corners of the watch.
let footShape = UnevenRoundedRectangle(bottomLeadingRadius: 40, bottomTrailingRadius: 40)

struct MainButton: View {
    let title: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(title).font(.system(size: 18, weight: .heavy)).foregroundStyle(Color.ink)
                .frame(maxWidth: .infinity, minHeight: 46)
                .background(Color.lime, in: footShape)
                .contentShape(footShape)
        }
        .buttonStyle(.plain)
    }
}

struct NumberBox: View {
    let value: String
    let unit: String
    var on = false
    var size: CGFloat = 36
    var body: some View {
        VStack(spacing: 0) {
            Text(value).font(.system(size: size, weight: .heavy)).monospacedDigit().minimumScaleFactor(0.6).lineLimit(1)
            Text(unit).font(.system(size: 13)).foregroundStyle(Color.dim)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 5)
        .overlay(Rectangle().strokeBorder(on ? Color.lime : Color.line, lineWidth: on ? 2 : 1))
        .contentShape(Rectangle())
    }
}

/// The pulse and the time since the start, in one small line.
struct PulseLine: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var meter: Meter
    var since: Date?
    var body: some View {
        let from = since ?? store.session.started
        HStack(spacing: 14) {
            HStack(spacing: 4) {
                Image(systemName: "heart.fill").font(.system(size: 12)).foregroundStyle(Color.lime)
                Text(meter.pulse > 0 ? String(meter.pulse) : "—").accessibilityIdentifier("pulse")
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(meter.pulse > 0 ? "דופק \(meter.pulse)" : "אין עדיין דופק")
            .accessibilityIdentifier("pulse")
            #if DEBUG
            .accessibilityValue(meter.trace + (meter.problem.map { " problem: " + $0 } ?? ""))
            #endif
            TimelineView(.periodic(from: from, by: 1)) { t in
                Text(clockText(max(0, t.date.timeIntervalSince(from).rounded(.down))))
            }
        }
        .font(.system(size: 15, weight: .semibold)).monospacedDigit()
    }
}

struct StartView: View {
    @EnvironmentObject var store: Store
    private var title: String {
        if let p = store.plan { return p.title }
        if store.run != nil { return "ריצה" }
        return store.session.plan.isEmpty ? "עוד אין אימון" : "אימון כוח"
    }
    private var line: String {
        if store.saved || store.isDone { return "כבר בוצע היום" }
        if let p = store.plan { return planLine(p) }
        if let r = store.run { return runLine(r.steps) }
        let s = store.session
        return s.plan.isEmpty ? "פותחים את TEEP באייפון, והאימון של היום יגיע לכאן" : "\(s.plan.count) תרגילים · \(s.totalSets) סטים"
    }
    var body: some View {
        VStack(spacing: 6) {
            VStack(spacing: 4) {
                Text(title).font(.system(size: 25, weight: .heavy)).lineLimit(2).minimumScaleFactor(0.7)
                Text(line).font(.system(size: 15)).foregroundStyle(Color.dim)
            }
            .multilineTextAlignment(.center)
            .frame(maxHeight: .infinity)
            if !store.others.isEmpty {
                let shape = store.canBegin ? AnyShape(Rectangle()) : AnyShape(footShape)
                Button { store.choosing = true } label: {
                    Text("אימון אחר").font(.system(size: 16, weight: .semibold)).frame(maxWidth: .infinity, minHeight: store.canBegin ? 40 : 46)
                        .overlay(shape.stroke(Color.dim, lineWidth: 1)).contentShape(shape)
                }
                .buttonStyle(.plain).accessibilityIdentifier("other")
            }
            if store.canBegin {
                MainButton(title: "מתחילים") { store.begin() }.handGestureShortcut(.primaryAction).accessibilityIdentifier("begin")
            }
        }
        .padding(.horizontal, 6)
    }
}

/// Any workout, on any day: the list, then what is in it, then the start.
struct ChooseView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var picked: DayPlan.Other?

    var body: some View {
        // Down to the bottom edge, like the first screen.
        GeometryReader { g in
            page.frame(width: g.size.width, height: g.size.height + g.safeAreaInsets.bottom - 7)
        }
        #if DEBUG
        .onAppear { if ProcessInfo.processInfo.environment["TEEP_SCREEN"] == "otherplan" { picked = store.others.first } }
        #endif
    }

    /// "A" stays before the name: without the mark, a line that starts with a Latin letter runs from left to right.
    private func name(_ o: DayPlan.Other) -> some View { Text("\u{200F}" + o.title).lineLimit(1).minimumScaleFactor(0.7) }

    private var page: some View {
        VStack(spacing: 6) {
            if let o = picked {
                name(o).font(.system(size: 19, weight: .heavy))
                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        if let r = o.run { row(runLine(r), r.count == 1 ? r[0].hr.map { "דופק עד \($0)" } ?? "בקצב נוח" : "\(r.count) שלבים") }
                        ForEach(Array(o.ex.enumerated()), id: \.offset) { _, e in
                            row(e.n, "\(e.s) סטים · \(e.r) חזרות · " + (e.w.map { $0 == 0 ? "משקל גוף" : weightText($0) + " ק״ג" } ?? "בוחרים משקל"))
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                MainButton(title: "מתחילים") { dismiss(); store.start(o) }.handGestureShortcut(.primaryAction).accessibilityIdentifier("beginOther")
            } else {
                Text("איזה אימון?").font(.system(size: 19, weight: .heavy))
                ScrollView {
                    VStack(spacing: 6) {
                        ForEach(store.others) { o in
                            Button { picked = o } label: {
                                VStack(alignment: .leading, spacing: 1) {
                                    name(o).font(.system(size: 17, weight: .heavy))
                                    Text(otherLine(o)).font(.system(size: 13)).foregroundStyle(Color.dim).lineLimit(1).minimumScaleFactor(0.8)
                                }
                                .padding(.horizontal, 10).frame(maxWidth: .infinity, minHeight: 50, alignment: .leading)
                                .overlay(Rectangle().strokeBorder(Color.dim, lineWidth: 1)).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain).accessibilityIdentifier("pick\(o.id)")
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 6)
        .foregroundStyle(Color.paper)
        .environment(\.layoutDirection, .rightToLeft)
    }

    private func row(_ name: String, _ line: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(name).font(.system(size: 15, weight: .semibold)).lineLimit(2)
            Text(line).font(.system(size: 13)).foregroundStyle(Color.dim).lineLimit(1).minimumScaleFactor(0.8)
        }
    }
}

/// The whole workout as a list: any exercise that has sets left can be the one now.
struct PickView: View {
    @EnvironmentObject var store: Store
    let close: () -> Void
    var body: some View {
        let s = store.session
        VStack(spacing: 6) {
            Text(s.restUntil == nil ? "מה עכשיו?" : "מה אחרי המנוחה?").font(.system(size: 19, weight: .heavy)).lineLimit(1).minimumScaleFactor(0.7)
            ScrollView {
                VStack(spacing: 6) {
                    ForEach(Array(s.plan.enumerated()), id: \.offset) { i, e in
                        let here = i == s.index
                        Button { store.go(i); close() } label: {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(e.name).font(.system(size: 16, weight: .heavy)).lineLimit(2).minimumScaleFactor(0.75)
                                Text("\(e.done) מתוך \(e.sets) סטים" + (e.isDone ? " · בוצע ✓" : here ? " · עכשיו" : ""))
                                    .font(.system(size: 13)).foregroundStyle(Color.dim).lineLimit(1).minimumScaleFactor(0.8)
                            }
                            .padding(.horizontal, 10).frame(maxWidth: .infinity, minHeight: 50, alignment: .leading)
                            .overlay(Rectangle().strokeBorder(here ? Color.lime : e.isDone ? Color.line : Color.dim, lineWidth: here ? 2 : 1))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).disabled(!s.canGo(i)).accessibilityIdentifier("go\(i)")
                    }
                }
            }
        }
        .padding(.horizontal, 6)
        .foregroundStyle(Color.paper)
        .environment(\.layoutDirection, .rightToLeft)
    }
}

struct StopView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var listing = false
    var body: some View {
        if listing { PickView { dismiss() } } else { menu }
    }
    private var menu: some View {
        let s = store.session
        return VStack(spacing: 6) {
            if store.run == nil, let e = s.changing {
                Text("\(e.name) · \(e.sets) סטים").font(.system(size: 15, weight: .heavy)).lineLimit(1).minimumScaleFactor(0.7)
                    .accessibilityIdentifier("setsNow")
                HStack(spacing: 8) {
                    change("עוד סט") { store.addSet() }.accessibilityIdentifier("addSet")
                    change("סט פחות") { store.dropSet(); if store.session.finished { dismiss() } }
                        .disabled(!s.canDropSet).opacity(s.canDropSet ? 1 : 0.4).accessibilityIdentifier("dropSet")
                }
                if s.plan.count > 1 {
                    Button { listing = true } label: {
                        Text("לבחור תרגיל אחר").font(.system(size: 15, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.6)
                            .padding(.horizontal, 6).frame(maxWidth: .infinity, minHeight: 40)
                            .overlay(Rectangle().strokeBorder(Color.dim, lineWidth: 1)).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityIdentifier("pickExercise")
                }
            } else {
                Text("לסיים את האימון?").font(.system(size: 19, weight: .heavy))
            }
            Text(store.run != nil ? "מה שרצת עד עכשיו נשמר" : s.logs.isEmpty ? "עוד אין סטים, אז לא יישמר כלום" : "\(s.logs.count) מתוך \(s.totalSets) סטים. מה שעשית נשמר")
                .font(.system(size: 14)).multilineTextAlignment(.center).lineLimit(store.run == nil ? 1 : 2).minimumScaleFactor(0.7)
            Button { dismiss(); store.endNow() } label: {
                Text("לסיים עכשיו").font(.system(size: 16, weight: .semibold)).frame(maxWidth: .infinity, minHeight: 44)
                    .overlay(Rectangle().strokeBorder(Color.dim, lineWidth: 1)).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityIdentifier("endNow")
        }
        .padding(.horizontal, 6)
        .foregroundStyle(Color.paper)
        .environment(\.layoutDirection, .rightToLeft)
    }

    private func change(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(size: 16, weight: .heavy)).foregroundStyle(Color.ink).lineLimit(1).minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, minHeight: 40).background(Color.lime).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct SetView: View {
    enum Field { case weight, reps }
    @EnvironmentObject var store: Store
    @State private var field = Field.weight
    @State private var crown = 0.0
    @FocusState private var focused: Bool

    private var top: Double { field == .weight ? Double(Session.ladder.count - 1) : 100 }
    private var bottom: Double { field == .weight ? 0 : 1 }

    var body: some View {
        let s = store.session
        VStack(spacing: 8) {
            Button { store.picking = true } label: {
                HStack(spacing: 6) {
                    Text(s.exercise?.name ?? "").font(.system(size: 19, weight: .heavy))
                        .lineLimit(2).minimumScaleFactor(0.7).multilineTextAlignment(.center)
                    Image(systemName: "chevron.down").font(.system(size: 12, weight: .heavy)).foregroundStyle(Color.dim)
                }
                .padding(.horizontal, 6).frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay(Rectangle().strokeBorder(Color.line, lineWidth: 1)).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityIdentifier("exercise")
            if let w = s.exercise?.lastWeight, let r = s.exercise?.lastReps {
                Text("קודם: \(w == 0 ? "משקל גוף" : weightText(w) + " ק״ג"), \(r) חזרות").font(.system(size: 13)).foregroundStyle(Color.dim)
                    .lineLimit(1).minimumScaleFactor(0.8)
            }
            PulseLine()
            HStack(spacing: 8) {
                Button { pick(.weight) } label: {
                    NumberBox(value: s.choosing ? "?" : s.weight == 0 ? "—" : weightText(s.weight), unit: s.choosing ? "ק״ג" : s.weight == 0 ? "משקל גוף" : "ק״ג", on: field == .weight)
                }
                .accessibilityIdentifier("weight")
                Button { pick(.reps) } label: {
                    NumberBox(value: String(s.reps), unit: "חזרות", on: field == .reps)
                }
                .accessibilityIdentifier("reps")
            }
            .buttonStyle(.plain)
            .focusable()
            .focused($focused)
            .digitalCrownRotation($crown, from: bottom, through: top, by: 1, sensitivity: .low, isContinuous: false, isHapticFeedbackEnabled: true)
            MainButton(title: s.choosing ? "מסובבים למשקל" : "סיימתי סט") { store.finishSet() }.opacity(s.choosing ? 0.55 : 1).handGestureShortcut(.primaryAction).accessibilityIdentifier("finish")
        }
        .padding(.horizontal, 6)
        .onAppear { pick(.weight) }
        .onChange(of: crown) { _, v in turn(Int(v.rounded())) }
        // the exercise or the numbers may change from the list or from the iPhone
        .onChange(of: store.session.index) { pick(.weight) }
        .onChange(of: store.session.weight) { if field == .weight { crown = Double(Session.rung(store.session.weight)) } }
        .onChange(of: store.session.reps) { if field == .reps { crown = Double(store.session.reps) } }
    }

    private func pick(_ f: Field) {
        field = f
        crown = f == .weight ? Double(Session.rung(store.session.weight)) : Double(store.session.reps)
        focused = true
    }

    private func turn(_ n: Int) {
        if field == .weight {
            guard n != Session.rung(store.session.weight) else { return }
            let w = Session.ladder[min(max(n, 0), Session.ladder.count - 1)]
            if w != store.session.weight { store.session.weight = w; store.session.choosing = false }
        } else {
            let r = min(max(n, 1), 100)
            if r != store.session.reps { store.session.reps = r }
        }
    }
}

struct RestView: View {
    @EnvironmentObject var store: Store

    var body: some View {
        let s = store.session
        VStack(spacing: 6) {
            TimelineView(.periodic(from: .now, by: 0.5)) { t in
                VStack(spacing: 4) {
                    Text(clockText(s.restLeft(now: t.date))).font(.system(size: s.asking == nil ? 60 : 40, weight: .heavy)).monospacedDigit()
                        .minimumScaleFactor(0.6).lineLimit(1).accessibilityIdentifier("clock")
                    Bar(share: s.restShare(now: t.date))
                }
            }
            PulseLine()
            if s.asking != nil {
                EffortRow().frame(maxHeight: .infinity)
            } else {
            Button { store.picking = true } label: {
            VStack(spacing: 0) {
                Text(s.lastAt != s.index ? "הבא: \(s.exercise?.name ?? "")" : "הבא: סט \(s.setsDone + 1) מתוך \(s.exercise?.sets ?? 0)")
                Text(s.choosing ? "בוחרים משקל · \(s.reps) חזרות" : s.weight == 0 ? "משקל גוף · \(s.reps) חזרות" : "\(weightText(s.weight)) ק״ג · \(s.reps) חזרות")
            }
            .font(.system(size: 14)).lineLimit(1).minimumScaleFactor(0.75)
            .padding(.horizontal, 6).frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(Rectangle().strokeBorder(Color.line, lineWidth: 1)).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityIdentifier("exercise")
            }
            HStack(spacing: 8) {
                small("עוד 30 שנ׳", .leading, UnevenRoundedRectangle(bottomLeadingRadius: 40)) { store.session.addRest(30, now: Date()) }
                    .accessibilityIdentifier("more")
                small("דילוג", .trailing, UnevenRoundedRectangle(bottomTrailingRadius: 40)) { store.session.endRest() }
                    .handGestureShortcut(.primaryAction)
                    .accessibilityIdentifier("skip")
            }
        }
        .padding(.horizontal, 6)
        .task(id: s.restUntil) {
            guard let end = s.restUntil else { return }
            try? await Task.sleep(for: .seconds(max(0, end.timeIntervalSinceNow)))
            if !Task.isCancelled { store.restOver() }
        }
    }

    private func small(_ title: String, _ outer: Edge.Set, _ shape: UnevenRoundedRectangle, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(size: 15, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
                .padding(outer, 10).padding(.horizontal, 3).padding(.bottom, 4)
                .frame(maxWidth: .infinity, minHeight: 46)
                .overlay(shape.strokeBorder(Color.dim, lineWidth: 1))
                .contentShape(shape)
        }
        .buttonStyle(.plain)
    }
}

/// "How many reps were left?", in one press.
struct EffortRow: View {
    @EnvironmentObject var store: Store
    var height: CGFloat = 32
    var body: some View {
        VStack(spacing: 5) {
            Text("כמה חזרות עוד יכולת?").font(.system(size: 14, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
            HStack(spacing: 6) {
                ForEach([(Effort.none, "0"), (.few, "\u{2066}1–2\u{2069}"), (.many, "\u{2066}3+\u{2069}")], id: \.0) { e, name in
                    Button { store.session.answer(e) } label: {
                        Text(name).font(.system(size: 18, weight: .heavy)).frame(maxWidth: .infinity, minHeight: height)
                            .overlay(Rectangle().strokeBorder(Color.dim, lineWidth: 1)).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("effort\(e.rawValue)")
                }
            }
        }
    }
}

struct AskView: View {
    @EnvironmentObject var store: Store
    var body: some View {
        VStack(spacing: 8) {
            Text(store.session.asking ?? "").font(.system(size: 19, weight: .heavy)).lineLimit(2).minimumScaleFactor(0.75)
                .multilineTextAlignment(.center).frame(maxHeight: .infinity)
            EffortRow(height: 54)
            Button { store.session.answer(nil) } label: {
                Text("דילוג").font(.system(size: 15, weight: .semibold)).frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityIdentifier("noAnswer")
        }
        .padding(.horizontal, 6)
    }
}

struct DoneView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var meter: Meter

    var body: some View {
        let s = store.session
        VStack(spacing: 8) {
            Text("כל הכבוד").font(.system(size: 22, weight: .heavy)).accessibilityIdentifier("done")
            HStack(spacing: 8) {
                NumberBox(value: String(s.logs.count), unit: s.logs.count >= s.totalSets ? "סטים" : "מתוך \(s.totalSets) סטים", size: 28)
                NumberBox(value: String(s.minutes), unit: "דקות", size: 28)
            }
            HStack(spacing: 4) {
                fact(meter.average, "דופק ממוצע")
                fact(meter.highest, "דופק מרבי")
                fact(meter.calories, "קלוריות")
            }
            .frame(maxHeight: .infinity)
            MainButton(title: "סיום") { store.close() }.handGestureShortcut(.primaryAction).accessibilityIdentifier("save")
        }
        .padding(.horizontal, 6)
    }

    private func fact(_ n: Int, _ name: String) -> some View {
        VStack(spacing: 0) {
            Text(n > 0 ? String(n) : "—").font(.system(size: 19, weight: .heavy)).monospacedDigit()
            Text(name).font(.system(size: 12)).foregroundStyle(Color.dim).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
    }
}
