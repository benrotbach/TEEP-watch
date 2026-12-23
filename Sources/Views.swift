import SwiftUI

extension Color {
    static let ink = Color(red: 13 / 255, green: 12 / 255, blue: 10 / 255)
    static let paper = Color(red: 239 / 255, green: 235 / 255, blue: 224 / 255)
    static let lime = Color(red: 215 / 255, green: 1, blue: 46 / 255)
    static let dim = Color(red: 189 / 255, green: 184 / 255, blue: 171 / 255)
    static let line = Color(red: 87 / 255, green: 83 / 255, blue: 74 / 255)
}

/// Square on top, round at the bottom, so it follows the corners of the watch.
let footShape = UnevenRoundedRectangle(bottomLeadingRadius: 26, bottomTrailingRadius: 26)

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
            Text(s.exercise?.name ?? "").font(.system(size: 19, weight: .heavy))
                .lineLimit(2).minimumScaleFactor(0.75).multilineTextAlignment(.center)
                .frame(maxHeight: .infinity)
            HStack(spacing: 8) {
                Button { pick(.weight) } label: {
                    NumberBox(value: s.weight == 0 ? "—" : weightText(s.weight), unit: s.weight == 0 ? "משקל גוף" : "ק״ג", on: field == .weight)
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
            MainButton(title: "סיימתי סט") { store.finishSet() }.accessibilityIdentifier("finish")
        }
        .padding(.horizontal, 6)
        .navigationTitle("סט \(s.setsDone + 1) מתוך \(s.exercise?.sets ?? 0)")
        .onAppear { pick(.weight) }
        .onChange(of: crown) { _, v in turn(Int(v.rounded())) }
    }

    private func pick(_ f: Field) {
        field = f
        crown = f == .weight ? Double(Session.rung(store.session.weight)) : Double(store.session.reps)
        focused = true
    }

    private func turn(_ n: Int) {
        if field == .weight {
            let w = Session.ladder[min(max(n, 0), Session.ladder.count - 1)]
            if w != store.session.weight { store.session.weight = w }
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
                    Text(clockText(s.restLeft(now: t.date))).font(.system(size: 60, weight: .heavy)).monospacedDigit()
                        .minimumScaleFactor(0.6).lineLimit(1).accessibilityIdentifier("clock")
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Color.line
                            Color.lime.frame(width: g.size.width * s.restShare(now: t.date))
                        }
                    }
                    .frame(height: 6)
                }
            }
            VStack(spacing: 0) {
                Text(s.setsDone == 0 ? "הבא: \(s.exercise?.name ?? "")" : "הבא: סט \(s.setsDone + 1) מתוך \(s.exercise?.sets ?? 0)")
                Text(s.weight == 0 ? "משקל גוף · \(s.reps) חזרות" : "\(weightText(s.weight)) ק״ג · \(s.reps) חזרות")
            }
            .font(.system(size: 14)).lineLimit(1).minimumScaleFactor(0.75)
            .frame(maxHeight: .infinity)
            HStack(spacing: 8) {
                small("עוד 30 שנ׳", UnevenRoundedRectangle(bottomLeadingRadius: 26)) { store.session.addRest(30, now: Date()) }
                    .accessibilityIdentifier("more")
                small("דילוג", UnevenRoundedRectangle(bottomTrailingRadius: 26)) { store.session.endRest() }
                    .accessibilityIdentifier("skip")
            }
        }
        .padding(.horizontal, 6)
        .navigationTitle("מנוחה")
        .task(id: s.restUntil) {
            guard let end = s.restUntil else { return }
            try? await Task.sleep(for: .seconds(max(0, end.timeIntervalSinceNow)))
            if !Task.isCancelled { store.restOver() }
        }
    }

    private func small(_ title: String, _ shape: UnevenRoundedRectangle, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(size: 15, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, minHeight: 42)
                .overlay(shape.strokeBorder(Color.dim, lineWidth: 1))
                .contentShape(shape)
        }
        .buttonStyle(.plain)
    }
}

struct DoneView: View {
    @EnvironmentObject var store: Store

    var body: some View {
        let s = store.session
        VStack(spacing: 8) {
            Text("כל הכבוד").font(.system(size: 25, weight: .heavy)).accessibilityIdentifier("done")
            HStack(spacing: 8) {
                NumberBox(value: String(s.logs.count), unit: "סטים", size: 30)
                NumberBox(value: String(s.minutes), unit: "דקות", size: 30)
            }
            Text(s.logs.count >= s.totalSets ? "כל התרגילים בוצעו" : "\(s.logs.count) מתוך \(s.totalSets) סטים")
                .font(.system(size: 14)).frame(maxHeight: .infinity)
            if store.saved {
                Text("נשמר בשעון").font(.system(size: 18, weight: .heavy)).frame(maxWidth: .infinity, minHeight: 46)
            } else {
                MainButton(title: "שמירה") { store.saved = true }.accessibilityIdentifier("save")
            }
        }
        .padding(.horizontal, 6)
        .navigationTitle("סיום")
    }
}
