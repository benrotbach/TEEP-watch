import SwiftUI

struct Bar: View {
    let share: Double
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Color.line
                Color.lime.frame(width: g.size.width * share)
            }
        }
        .frame(height: 6)
    }
}

/// The step that is running now: what is left, how fast, and how fast it should be.
struct RunView: View {
    @EnvironmentObject var store: Store
    let run: RunSession

    var body: some View {
        let now = Date(), s = run.step
        VStack(spacing: 6) {
            Text(s?.t != nil ? clockText(run.left(now: now)) : metersText(run.left(now: now).rounded(.up)))
                .font(.system(size: 44, weight: .heavy)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                .accessibilityIdentifier("left")
            Bar(share: run.share(now: now))
            PulseLine(since: run.started)
            VStack(spacing: 0) {
                Text(headline(s, now)).font(.system(size: 20, weight: .heavy)).monospacedDigit()
                    .foregroundStyle(run.off == nil ? Color.paper : Color.lime)
                Text(aim(s)).font(.system(size: 14)).foregroundStyle(Color.dim)
            }
            .lineLimit(1).minimumScaleFactor(0.7)
            .frame(maxHeight: .infinity)
            MainButton(title: run.index + 1 < run.steps.count ? "לשלב הבא" : "סיימתי") { store.nextStep() }
                .handGestureShortcut(.primaryAction).accessibilityIdentifier("nextStep")
        }
        .padding(.horizontal, 6)
        .overlay { if let f = run.off, run.warns(now: now) { RunAlert(feel: f, number: run.toldNumber, step: s) } }
    }

    private func headline(_ s: RunStep?, _ now: Date) -> String {
        switch run.off {
        case .fast: return "מהר מדי, להאט"
        case .slow: return "אפשר להגביר"
        case .pulse: return "דופק גבוה, להאט"
        case nil: return run.pace(now: now).map { "קצב \(paceText($0))" } ?? metersText(run.distance) + " עד עכשיו"
        }
    }
    private func aim(_ s: RunStep?) -> String {
        if let lo = s?.lo, let hi = s?.hi { return "היעד: \u{2066}\(paceText(lo))–\(paceText(hi))\u{2069} לק״מ" }
        if let hr = s?.hr { return "דופק עד \(hr)" }
        return run.index + 1 < run.steps.count ? "הבא: \(run.steps[run.index + 1].n)" : "בקצב נוח"
    }
}

/// Outside the range: for a few seconds it fills the screen, so one look while running is enough. Red = slow down, lime = faster.
struct RunAlert: View {
    let feel: RunSession.Feel
    let number: Double?
    let step: RunStep?

    var body: some View {
        VStack(spacing: 2) {
            Text(feel == .slow ? "להגביר" : "להאט").font(.system(size: 34, weight: .black))
            Text(number.map { feel == .pulse ? String(Int($0)) : paceText($0) } ?? "—").font(.system(size: 64, weight: .black)).monospacedDigit()
            Text(goal).font(.system(size: 18, weight: .heavy)).monospacedDigit()
        }
        .lineLimit(1).minimumScaleFactor(0.6).foregroundStyle(Color.ink).padding(.horizontal, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity).background(feel == .slow ? Color.lime : Color.stop, ignoresSafeAreaEdges: [.horizontal, .bottom])
        .accessibilityElement(children: .combine).accessibilityIdentifier("alert")
    }
    private var goal: String {
        if feel == .pulse { return "דופק · עד \(step?.hr ?? 0)" }
        return "קצב · היעד \u{2066}\(paceText(step?.lo ?? 0))–\(paceText(step?.hi ?? 0))\u{2069}"
    }
}

struct RunDoneView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var meter: Meter
    let run: RunSession

    var body: some View {
        VStack(spacing: 8) {
            Text("כל הכבוד").font(.system(size: 22, weight: .heavy)).accessibilityIdentifier("done")
            HStack(spacing: 8) {
                NumberBox(value: String(format: "%.2f", run.distance / 1000), unit: "ק״מ", size: 28)
                NumberBox(value: clockText(run.seconds), unit: "זמן", size: 28)
            }
            HStack(spacing: 4) {
                Fact(text: run.distance >= 200 ? paceText(run.seconds / run.distance * 1000) : "—", name: "קצב ממוצע")
                Fact(text: meter.average > 0 ? String(meter.average) : "—", name: "דופק ממוצע")
                Fact(text: meter.calories > 0 ? String(meter.calories) : "—", name: "קלוריות")
            }
            .frame(maxHeight: .infinity)
            MainButton(title: "סיום") { store.close() }.handGestureShortcut(.primaryAction).accessibilityIdentifier("save")
        }
        .padding(.horizontal, 6)
    }
}

struct Fact: View {
    let text: String
    let name: String
    var body: some View {
        VStack(spacing: 0) {
            Text(text).font(.system(size: 19, weight: .heavy)).monospacedDigit()
            Text(name).font(.system(size: 12)).foregroundStyle(Color.dim).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
    }
}
