import Foundation

var failed = 0
func check(_ ok: Bool, _ what: String) { print(ok ? "ok   " + what : "FAIL " + what); if !ok { failed += 1 } }

func copyable(_ s: Session) -> Bool { (try? JSONDecoder().decode(Session.self, from: JSONEncoder().encode(s))) == s }
let t0 = Date(timeIntervalSince1970: 1_800_000_000)
var s = Session(plan: Session.sample, started: t0.addingTimeInterval(-600))
s.begin(now: t0)
s.begin(now: t0.addingTimeInterval(50))
check(s.begun && s.started == t0, "the time counts from the first press on start")
check(s.totalSets == 12, "12 sets planned")
s.weight = 62.5
s.finishSet(now: t0)
check(s.logs.count == 1 && s.logs[0].weight == 62.5, "the changed weight is logged")
check(s.weight == 62.5, "the changed weight stays for the next set")
check(s.restLeft(now: t0) == 90, "a rest of 90 seconds starts")
s.finishSet(now: t0)
check(s.logs.count == 1, "a set cannot be finished during the rest")
s.addRest(30, now: t0.addingTimeInterval(10))
check(s.restLeft(now: t0.addingTimeInterval(10)) == 110, "30 more seconds")
check(s.restLeft(now: t0.addingTimeInterval(500)) == 0, "the rest does not go below zero")
s.endRest()
for i in 0..<2 { s.finishSet(now: t0.addingTimeInterval(Double(i))); s.endRest() }
check(s.index == 1 && s.setsDone == 0 && s.weight == 50, "next exercise with its own weight")
for i in 0..<9 { s.endRest(); s.finishSet(now: t0.addingTimeInterval(Double(i) * 200)) }
check(s.finished && s.logs.count == 12 && s.restUntil == nil, "finished after 12 sets, with no rest")
check(s.minutes == 27, "minutes from the start to the last set")
check(s.asking == "פשיטת מרפקים בכבל", "asks about the last exercise too")
s.answer(.few)
check(s.asking == nil && s.effort["פשיטת מרפקים בכבל"] == .few, "one answer for each exercise")
var q = Session(plan: Session.sample, started: t0)
q.finishSet(now: t0); q.endRest()
check(q.asking == nil, "no question in the middle of an exercise")
q.finishSet(now: t0); q.endRest(); q.finishSet(now: t0)
check(q.asking == "לחיצת חזה במכונה", "a question after the last set of an exercise")
q.answer(nil)
check(q.asking == nil && q.effort.isEmpty, "the question can be skipped")
var cut = Session(plan: Session.sample, started: t0)
cut.finishSet(now: t0.addingTimeInterval(60))
cut.endNow()
check(cut.finished && cut.logs.count == 1 && cut.restUntil == nil, "ending early keeps the sets that were done")
var m = Session(plan: Session.sample, started: t0)
m.addSet()
check(m.totalSets == 12, "no set is added before the start")
m.begin(now: t0)
m.addSet()
check(m.plan[0].sets == 4 && m.totalSets == 13 && m.index == 0, "one more set of this exercise")
m.dropSet()
check(m.plan[0].sets == 3 && m.setsDone == 0, "and one less again")
m.weight = 65
for _ in 0..<3 { m.endRest(); m.finishSet(now: t0) }
m.answer(.few)
check(m.index == 1 && m.changing?.name == m.plan[0].name && !m.canDropSet, "in the rest after the last set it is about the exercise that was just done")
m.addSet()
check(m.index == 0 && m.setsDone == 3 && m.plan[0].sets == 4 && m.weight == 65 && m.restUntil != nil && m.asking == nil, "one more set goes back to it, with the same weight and the same rest")
m.endRest(); m.finishSet(now: t0)
check(m.index == 1 && m.logs.count == 4 && m.weight == 50 && m.asking == m.plan[0].name, "then the next exercise, and the question comes again")
m.addSet(); m.dropSet()
check(m.index == 1 && m.setsDone == 0 && m.plan[0].sets == 4 && m.restUntil != nil, "an extra set that is not wanted after all")
m.endRest()
check(m.changing?.name == m.plan[1].name, "after the rest it is about the next exercise")
var one = Session(plan: [Exercise(name: "א", weight: 10, reps: 8, sets: 2)], started: t0)
one.begin(now: t0); one.finishSet(now: t0); one.dropSet()
check(one.finished && one.restUntil == nil && one.logs.count == 1 && one.asking == "א", "taking off the last set ends the workout")
var j = Session(plan: Session.sample, started: t0)
let names = j.plan.map(\.name)
check(!j.canGo(1), "no choice before the start")
j.begin(now: t0)
j.weight = 65; j.finishSet(now: t0)
j.go(1)
check(j.exercise?.name == names[1] && j.weight == 50 && j.restUntil != nil && j.lastAt == 0 && j.asking == nil, "another exercise can be chosen during the rest, and the rest goes on")
j.weight = 55; j.endRest(); j.finishSet(now: t0); j.endRest()
j.go(0)
check(j.setsDone == 1 && j.weight == 65 && j.totalSets == 12, "going back goes on from the same set, with the same weight")
j.go(1)
check(j.setsDone == 1 && j.weight == 55, "and the other one waits where it was left")
j.finishSet(now: t0); j.endRest(); j.finishSet(now: t0)
check(j.exercise?.name == names[2] && j.asking == names[1] && !j.canGo(1), "after its last set the list goes on, and what is done cannot be chosen")
j.go(3); j.go(0)
check(j.asking == names[1] && j.changing?.name == names[1], "the question still is about the exercise that was done")
for _ in 0..<8 { j.endRest(); j.finishSet(now: t0) }
check(j.finished && j.logs.count == 12 && j.plan.allSatisfy(\.isDone), "all the sets are done in the end, also the ones that were left")
j.day = "2026-12-25"
let sent = j.result!.sets.map(\.n)
check(sent.count == 12 && zip(sent, sent.dropFirst()).filter { $0 != $1 }.count == 3 && sent[0] == names[0], "TEEP gets each exercise in one piece")
check(copyable(j), "the mixed workout is saved and loaded")
var pickFirst = Session(plan: [Exercise(name: "א", weight: 0, reps: 8, sets: 1, choose: true), Exercise(name: "ב", weight: 20, reps: 8, sets: 1)], started: t0)
pickFirst.begin(now: t0); pickFirst.go(1); pickFirst.go(0)
check(pickFirst.choosing, "a weight that was not chosen is still asked for")

// The same workout on the iPhone
var w = Session(plan: Session.sample, started: t0); w.begin(now: t0)
func tell(_ act: LiveCommand.Act, _ value: Int? = nil, weight: Double? = nil, reps: Int? = nil, step: String? = nil) -> Bool {
    w.obey(LiveCommand(act: act, id: w.id, step: step ?? w.step, value: value, weight: weight, reps: reps), now: t0)
}
let before = w.step
check(tell(.numbers, weight: 62.5) && w.weight == 62.5 && w.step == before, "the weight is changed from the iPhone")
check(tell(.done, weight: 62.5, reps: 9) && w.logs == [SetLog(name: names[0], weight: 62.5, reps: 9, at: t0)], "a set is finished from the iPhone")
check(!tell(.done, step: before) && w.logs.count == 1, "the same press twice counts once")
check(!tell(.done) && w.logs.count == 1, "and no set during the rest")
let seen = Live.read(try JSONEncoder().encode(w.live(now: t0, pulse: 118)))!
check(seen == w.live(now: t0, pulse: 118) && seen.left(t0) == 90 && seen.now?.d == 1 && seen.next?.n == names[1] && seen.did == [.init(w: 62.5, r: 9)] && !seen.fresh, "the iPhone sees the same workout")
check(tell(.more) && w.restLeft(now: t0) == 120 && tell(.pick, 2) && w.index == 2 && w.live(now: t0, pulse: 0).fresh, "longer rest and another exercise")
check(tell(.skip) && w.restUntil == nil && !tell(.skip), "the rest is ended once")
check(!tell(.pick, 9) && !tell(.effort, 1) && !tell(.numbers, weight: -5, step: "x"), "what does not fit is refused")
check(!w.obey(LiveCommand(act: .done, id: "another", step: w.step), now: t0), "a press for another workout is refused")
w.dropSet(); w.dropSet()
check(tell(.done) && w.asking == names[2] && tell(.effort, 3) && w.effort[names[2]] == .many, "the question is answered from the iPhone")
w.endNow()
check(w.live(now: t0, pulse: 0).over && w.live(now: t0, pulse: 0).now == nil && !tell(.done), "nothing more after the end")
check(Live.read(Data("{}".utf8)) == nil && Live.read(Data()) == nil, "nonsense is not a workout")
let copy = try JSONDecoder().decode(Session.self, from: JSONEncoder().encode(s))
check(copy == s, "saving and loading gives the same workout")
check(Session.ladder.prefix(8) == [0, 2, 4, 6, 8, 10, 12.5, 15], "weights go 2 to 10, then 2.5 steps")
check(Session.ladder[Session.rung(60)] == 60, "60 is on the ladder")
check(clockText(65) == "1:05" && clockText(0) == "0:00", "clock text")
check(weightText(60) == "60" && weightText(62.5) == "62.5", "weight text")
// From TEEP to the watch and back. The message is what pw-watch.js gets from the page itself.
let fromPage = #"{"v":1,"day":"2026-12-20","title":"גוף מלא","kind":"strength","done":false,"rest":45,"ex":[{"n":"סקוואט במכונת סמית","w":null,"r":8,"s":2},{"n":"לחיצת חזה במכונה","w":60,"r":8,"s":1,"lw":57.5,"lr":10},{"n":"כפיפות בטן","w":0,"r":15,"s":1}]}"#
let day = DayPlan.read(Data(fromPage.utf8))!
var d = Session(day, started: t0)
check(d.day == "2026-12-20" && d.plan.count == 3 && d.totalSets == 4, "the plan of the page is read")
d.begin(now: t0)
d.finishSet(now: t0)
check(d.choosing && d.logs.isEmpty, "no set before the weight is chosen")
d.weight = 40; d.choosing = false
d.finishSet(now: t0)
check(d.logs.count == 1 && d.restLeft(now: t0) == 45, "the rest is as long as in TEEP")
d.endRest(); d.finishSet(now: t0); d.answer(.many); d.endRest()
check(!d.choosing && d.weight == 60 && d.exercise?.lastWeight == 57.5, "the next exercise has its weight and its last time")
d.finishSet(now: t0); d.endRest(); d.endNow()
let back = d.result!
check(back.day == "2026-12-20" && back.sets.count == 3 && back.sets[0] == .init(n: "סקוואט במכונת סמית", w: 40, r: 8, t: 0) && back.eff == ["סקוואט במכונת סמית": 3], "the result carries day, sets and answers")
check(Session(day, started: t0).result == nil, "nothing to send when no set was done")
check(Session(plan: Session.sample, started: t0).day.isEmpty, "the invented workout is never sent")
for (what, bad) in [("another version", fromPage.replacingOccurrences(of: "\"v\":1", with: "\"v\":2")), ("negative weight", fromPage.replacingOccurrences(of: "\"w\":60", with: "\"w\":-60")), ("not JSON", "hello")] {
    check(DayPlan.read(Data(bad.utf8)) == nil, "refused: " + what)
}
// Warm-up sets and supersets
let dressed = #"{"v":1,"day":"2026-12-20","title":"א","kind":"strength","done":false,"rest":90,"ex":[{"n":"א","w":60,"r":10,"s":3,"g":1,"wu":[[30,8],[45,5]]},{"n":"ב","w":50,"r":10,"s":3,"g":1,"wu":[[25,8]]},{"n":"ג","w":20,"r":12,"s":1,"wu":[[-5,8],[1]]}]}"#
var z = Session(DayPlan.read(Data(dressed.utf8))!, started: t0)
var zt = t0
func press() { zt += 30; z.finishSet(now: zt) }
z.begin(now: zt)
check(z.weight == 30 && z.reps == 8 && z.place == "חימום 1 מתוך 2" && z.plan[2].warm == nil, "a warm-up set comes first, and nonsense is no warm-up")
let warmStep = z.step
z.weight = 32.5; press()
check(z.logs.isEmpty && z.restLeft(now: zt) == 45 && z.restName == "מנוחה קצרה" && z.weight == 45 && z.place == "חימום 2 מתוך 2", "it is not logged, and the rest is short")
z.endRest()
check(z.step != warmStep, "a late press on the iPhone does not count for the next warm-up set")
press(); z.endRest()
check(z.index == 1 && z.weight == 25 && z.warming, "the warm-up of the other exercise comes before the first round")
z.skipWarm()
check(z.index == 0 && z.weight == 60 && z.reps == 10 && z.place == "סיבוב 1 מתוך 3" && z.pair?.then == "ב", "then round 1 with the working weight")
z.weight = 62.5; press()
check(z.index == 1 && z.restUntil == nil && z.weight == 50 && z.pair?.at == 2 && z.pair?.then == nil, "straight on to the other one")
z.finishSet(now: zt + 0.4)
check(z.logs.count == 1, "a double press counts once")
press()
check(z.index == 0 && z.restLeft(now: zt) == 90 && z.weight == 62.5 && z.place == "סיבוב 2 מתוך 3" && z.restName == "מנוחה" && z.round == ["א · 62.5 ק״ג", "ב · 50 ק״ג"] && z.asking == nil, "a rest after both, and the changed weight stays")
z.endRest(); press(); press(); z.endRest(); press()
check(z.index == 1 && z.place == "סיבוב 3 מתוך 3" && z.pair?.at == 2 && z.asking == nil, "the last round")
let zl = Live.read(try JSONEncoder().encode(z.live(now: t0, pulse: 100)))!
check(zl.place == "סיבוב 3 מתוך 3" && zl.two == 1 && zl.wm == nil, "the iPhone sees the round")
press()
check(z.index == 2 && z.restUntil != nil && z.asking == "ב", "then the next exercise")
z.answer(.few)
check(z.asking == "א", "and both are asked about")
z.answer(nil)
check(z.asking == nil && z.changing?.name == "ב", "once each")
z.endRest(); press()
check(z.finished && z.result!.sets.map(\.n) == ["א", "א", "א", "ב", "ב", "ב", "ג"] && z.result!.sets[0].w == 62.5, "TEEP gets the real sets only, each exercise in one piece")
check(copyable(z), "saved and loaded with warm-ups and a superset")
var y = Session(DayPlan.read(Data(dressed.utf8))!, started: t0); y.begin(now: t0); y.skipWarm(); y.skipWarm()
y.split(); y.finishSet(now: t0)
check(y.index == 0 && y.restUntil != nil && !y.paired && y.place == "סט 2 מתוך 3", "a superset that was taken apart goes on one by one")
var x4 = Session(plan: [Exercise(name: "א", weight: 10, reps: 8, sets: 1, group: 1), Exercise(name: "ב", weight: 20, reps: 8, sets: 3, group: 1)], started: t0)
x4.begin(now: t0); x4.finishSet(now: t0); x4.finishSet(now: t0 + 30)
check(x4.index == 1 && x4.restUntil != nil && x4.asking == "א" && x4.pair == nil, "when one has fewer sets, the other goes on alone")
x4.endRest(); x4.finishSet(now: t0 + 60)
check(x4.index == 1 && x4.restUntil != nil, "with a rest each time")
var c5 = Session(DayPlan.read(Data(dressed.utf8))!, started: t0); c5.begin(now: t0)
check(c5.obey(LiveCommand(act: .cool, id: c5.id, step: c5.step), now: t0) && c5.index == 1 && c5.obey(LiveCommand(act: .split, id: c5.id, step: c5.step), now: t0) && !c5.paired && !c5.obey(LiveCommand(act: .split, id: c5.id, step: c5.step), now: t0), "both can be told from the iPhone")

// Runs
let runPage = #"{"v":1,"day":"2026-12-20","title":"אינטרוולים","kind":"run","done":false,"rest":90,"ex":[],"run":[{"n":"חימום","t":600,"hr":140},{"n":"עבודה","m":400,"lo":290,"hi":300,"i":1,"of":2},{"n":"התאוששות","t":90,"i":1,"of":2},{"n":"עבודה","m":400,"lo":290,"hi":300,"i":2,"of":2},{"n":"קירור","t":300}]}"#
let runDay = DayPlan.read(Data(runPage.utf8))!
check(runDay.run?.count == 5 && day.run == nil, "the steps of a run are read, a strength day has none")
for (what, a, b) in [("a step with no length", "\"t\":600,", ""), ("a step with both", "\"m\":400,", "\"m\":400,\"t\":9,"), ("half a range", ",\"hi\":300", ""), ("a turned range", "\"lo\":290", "\"lo\":390"), ("pulse 300", "\"hr\":140", "\"hr\":300")] {
    let t = runPage.replacingOccurrences(of: a, with: b)
    check(t != runPage && DayPlan.read(Data(t.utf8)) == nil, "refused: " + what)
}
func at(_ s: Double) -> Date { t0.addingTimeInterval(s) }
/// Runs on by `secs` seconds at a pace, and gives back what the watch said and when.
func go(_ r: inout RunSession, _ secs: Int, pace: Double, pulse: Int = 120, clock: inout Double) -> [(Double, RunSession.Event)] {
    var said: [(Double, RunSession.Event)] = []
    for _ in 0..<secs {
        clock += 1
        if let e = r.tick(now: at(clock), distance: r.distance + 1000 / pace, pulse: pulse) { said.append((clock, e)) }
    }
    return said
}
var r = RunSession(steps: runDay.run!, day: "2026-12-20", started: t0), c = 0.0
check(r.tick(now: at(5), distance: 50, pulse: 100) == nil && r.distance == 0, "nothing counts before the start")
r.begin(now: t0)
var said = go(&r, 600, pace: 400, clock: &c)
check(said.count == 1 && said[0] == (600, .next) && r.index == 1, "the warm up ends after ten minutes")
check(abs(r.distance - 1500) < 1 && abs(r.stepFrom - 1500) < 1, "the work begins where the warm up ended")
said = go(&r, 117, pace: 295, clock: &c)
check(said.isEmpty && r.left(now: at(c)) < 5 && r.off == nil, "in the range: silence")
check(abs((r.pace(now: at(c)) ?? 0) - 295) < 1, "the pace is right")
said = go(&r, 3, pace: 295, clock: &c)
check(said.map(\.1) == [.next] && abs(r.stepFrom - 1900) < 1, "the work ends after 400 meters, to the meter")
check(r.pace(now: at(c)) == nil, "the pace starts again with each step")
said = go(&r, 90, pace: 600, clock: &c)
check(said.map(\.1) == [.next] && r.step?.i == 2, "the recovery ends after 90 seconds")
said = go(&r, 45, pace: 260, clock: &c)
check(said.map(\.1) == [.tooFast] && r.off == .fast, "too fast: said once, and not in the first 20 seconds")
said = go(&r, 15, pace: 260, clock: &c)
check(said.map(\.1) == [.tooFast], "still too fast: said again after 30 seconds")
var slow = RunSession(steps: [RunStep(n: "עבודה", m: 3000, lo: 290, hi: 300)], started: t0), c2 = 0.0
slow.begin(now: t0)
said = go(&slow, 60, pace: 303, clock: &c2)
check(said.isEmpty, "three seconds outside the range is only GPS noise")
said = go(&slow, 60, pace: 340, clock: &c2)
check(said.first?.1 == .tooSlow && said.count <= 3, "too slow is said too")
said = go(&slow, 60, pace: 295, clock: &c2)
check(said.last?.1 == .back && said.filter { $0.1 == .back }.count == 1 && slow.off == nil, "back in the range: said once, and then silence")
var hot = RunSession(steps: [RunStep(n: "ריצה", m: 5000, hr: 150)], started: t0), c3 = 0.0
hot.begin(now: t0)
said = go(&hot, 100, pace: 400, pulse: 160, clock: &c3)
check(said.map(\.1) == [.highPulse, .highPulse, .highPulse], "a high pulse is said every 30 seconds")
check(hot.toldNumber == 160 && hot.warns(now: at(c3)) == (c3 - said.last!.0 < 6), "the warning shows the pulse for a few seconds")
said = go(&hot, 30, pace: 400, pulse: 149, clock: &c3)
check(said.map(\.1) == [.highPulse], "just under the limit is not down yet")
said = go(&hot, 30, pace: 400, pulse: 0, clock: &c3)
check(said.isEmpty && hot.warned == .pulse, "a lost pulse is not a pulse that came down")
said = go(&hot, 30, pace: 400, pulse: 140, clock: &c3)
check(said.map(\.1) == [.back] && hot.warned == nil, "the pulse came down: said once")
said = go(&hot, 60, pace: 400, pulse: 150, clock: &c3)
check(said.isEmpty, "at the limit itself: silence")
said = go(&hot, 7, pace: 400, pulse: 155, clock: &c3)
check(said.isEmpty, "a short jump of the pulse is not told")
said = go(&hot, 20, pace: 400, pulse: 155, clock: &c3)
check(said.map(\.1) == [.highPulse] && hot.toldNumber == 155, "above the limit again: told again")
check(hot.tick(now: at(c3 + 1), distance: 0, pulse: 120) == nil && hot.distance > 200, "the distance never goes back")
r.skip(now: at(c))
check(r.step?.n == "קירור", "a step can be ended with a press")
said = go(&r, 300, pace: 420, clock: &c)
check(said.map(\.1) == [.finished] && r.finished && r.step == nil, "the run ends with its last step")
let ran = r.result(pulse: 141, highest: 170)!
check(ran.sets.isEmpty && ran.run!.laps.count == 5 && ran.run!.laps[1] == .init(n: "עבודה", m: 400, t: 118) && ran.run!.hr == 141, "the result carries every step")
check(abs(ran.run!.laps.reduce(0) { $0 + $1.m } - ran.run!.m) <= 3 && abs(ran.run!.laps.reduce(0) { $0 + $1.t } - ran.run!.t) <= 3, "the steps add up to the whole run")
var gap = RunSession(steps: runDay.run!, day: "x", started: t0)
gap.begin(now: t0)
check(gap.tick(now: at(605), distance: 1500, pulse: 0) == .next && gap.stepAt == at(600), "a late look does not make the warm up longer")
gap.end(now: at(630))
check(gap.finished && gap.laps.count == 2 && gap.result(pulse: 0, highest: 0)?.run?.hr == nil, "ending early keeps what was run")
var none = RunSession(steps: runDay.run!, day: "x", started: t0)
none.begin(now: t0); none.end(now: at(30))
check(none.result(pulse: 0, highest: 0) == nil, "a run that did not happen is not sent")
let runCopy = try JSONDecoder().decode(RunSession.self, from: JSONEncoder().encode(r))
check(runCopy == r, "a run is saved and loaded")
check(try JSONDecoder().decode(WorkoutResult.self, from: JSONEncoder().encode(ran)) == ran, "the result survives the way")
check(paceText(295) == "4:55" && metersText(400) == "400 מ׳" && metersText(6000) == "6 ק״מ" && metersText(1240) == "1.24 ק״מ", "pace and distance text")
var tz = Calendar(identifier: .gregorian); tz.timeZone = TimeZone(identifier: "Asia/Jerusalem")!
check(dayText(Date(timeIntervalSince1970: 1_798_063_200), tz) == "2026-12-24", "the day goes by the local clock")
// The watch face
let shelf = UserDefaults(suiteName: "teep-tests")!
shelf.set(Data(runPage.utf8), forKey: "today")
let noon = tz.date(from: DateComponents(year: 2026, month: 12, day: 20, hour: 12))!
check(Today.read(on: noon, tz, from: shelf)?.title == "אינטרוולים", "the face shows the plan of today")
check(Today.read(on: noon.addingTimeInterval(86_400), tz, from: shelf) == nil, "and nothing the day after")
shelf.removePersistentDomain(forName: "teep-tests")
check(planLine(runDay) == "2 חזרות של 400 מ׳" && planLine(day) == "3 תרגילים · 4 סטים", "one line for each kind of day")
// The runs that Health has
var utc = Calendar(identifier: .gregorian); utc.timeZone = TimeZone(identifier: "UTC")!
let runID = UUID(uuidString: "E621E1F8-C36C-495A-93FC-0C247A3E6E5F")!, early = Date(timeIntervalSince1970: 1_767_251_105)
let hr1 = HealthRun(id: runID, start: early, meters: 5012.4, seconds: 1799.6, pulse: 151.4, top: 999, calendar: utc)
check(hr1?.id == "e621e1f8c36c495a93fc0c24" && hr1?.at == "2026-01-01T07:05:05" && hr1?.m == 5012 && hr1?.t == 1800 && hr1?.hr == 151 && hr1?.top == nil, "a run from Health in plain numbers")
check(HealthRun(id: runID, start: early, meters: 90, seconds: 600, pulse: nil, top: nil) == nil && HealthRun(id: runID, start: early, meters: 5000, seconds: 20, pulse: nil, top: nil) == nil, "a run started by mistake is left out")
check(HealthRun.ours("com.teepapp.teep.watchkitapp") && !HealthRun.ours("com.apple.health.1234") && !HealthRun.ours("com.teepapp.teeper"), "TEEP's own runs are known")

// Another workout than the one of the day, in the words of the page
let morePage = """
{"v":1,"day":"2026-12-24","title":"עליון","kind":"strength","done":false,"rest":90,"ex":[{"n":"חזה","w":60,"r":10,"s":3}],"own":"A","more":[
{"id":"E","title":"ריצה קלה","ex":[],"run":[{"n":"ריצה","m":6000,"hr":150}]},{"id":"B","title":"B · רגליים","ex":[{"n":"סקוואט","w":null,"r":8,"s":3}]},
{"id":"Z","title":"x","ex":[{"n":"a","w":1,"r":1,"s":1}]},{"id":"A","title":"ריק","ex":[]}]}
"""
let moreDay = DayPlan.read(Data(morePage.utf8))!
func ids(_ d: String, _ done: Bool) -> String { moreDay.others(today: d, done: done).map(\.id).joined() }
check(ids("2026-12-24", false) == "BE", "the workout that waits today is not in the list, and nonsense is left out")
check(ids("2026-12-24", true) == "ABE" && ids("2026-12-25", false) == "ABE", "it is there once it was done, and on another day")
check(moreDay.others(today: "", done: true)[0].title == "A · עליון" && otherLine(moreDay.more![1]) == "תרגיל אחד · 3 סטים" && otherLine(moreDay.more![0]) == "6 ק״מ", "names and lines of the list")
check(day.more == nil && day.others(today: "", done: true).isEmpty, "a page that does not send a list still works")
var other = Session(moreDay.more![1], day: "2026-12-26", rest: 90, started: t0)
other.begin(now: t0)
check(other.choosing && other.exercise?.name == "סקוואט", "a chosen workout starts like any other")
other.weight = 40; other.choosing = false; other.finishSet(now: at(5))
check(other.result?.extra == "B" && other.result?.day == "2026-12-26", "the page is told which one it was")
check(String(data: try JSONEncoder().encode(other.result!), encoding: .utf8)!.contains("\"extra\":\"B\""), "in the word that the page reads")

// The days after today: the watch knows its workout also when the iPhone was not opened
let weekPage = morePage.replacingOccurrences(of: "\"own\":\"A\",\"more\"", with: "\"own\":\"A\",\"next\":[{\"day\":\"2026-12-25\",\"title\":\"רגליים\",\"kind\":\"strength\",\"own\":\"B\",\"ex\":[{\"n\":\"סקוואט\",\"w\":50,\"r\":8,\"s\":4}]},{\"day\":\"2026-12-26\",\"title\":\"מנוחה\",\"kind\":\"rest\",\"ex\":[]},{\"day\":\"2026-12-27\",\"title\":\"x\",\"kind\":\"strength\",\"ex\":[{\"n\":\"a\",\"w\":1,\"r\":0,\"s\":1}]}],\"more\"")
let week = DayPlan.read(Data(weekPage.utf8))!
let friday = week.on("2026-12-25")!
check(week.on("2026-12-24") == week && week.next?.count == 2, "the same day is the same plan, and a day that makes no sense is left out")
check(friday.title == "רגליים" && friday.ex.first?.w == 50 && !friday.done && Session(friday, started: t0).totalSets == 4, "the next day has its own workout")
check(friday.others(today: "2026-12-25", done: false).map(\.id).joined() == "AE" && friday.others(today: "2026-12-25", done: true).map(\.id).joined() == "ABE", "what can be chosen fits that day")
check(friday.on("2026-12-26")?.kind == "rest" && week.on("2026-12-27") == nil && week.on("2026-12-31") == nil && week.on("2026-12-23") == nil && moreDay.on("2026-12-25") == nil, "a day that is not known has no plan")
var finished = week; finished.done = true
check(finished.on("2026-12-25")?.done == false, "yesterday's done is not today's")

// Held for time, exercises that are added, and the list of the page
let timedPage = """
{"v":1,"day":"2026-12-25","title":"ליבה","kind":"strength","done":false,"rest":60,"ex":[{"n":"פלאנק צידי עם משקולות","w":10,"r":40,"s":2,"t":1,"lw":10,"lr":35},{"n":"פטישים","w":12.5,"r":10,"s":2}],
"names":[{"n":"מתח","w":0,"r":8,"s":3},{"n":"","w":0,"r":8,"s":3}],"cat":{"r":8,"s":3,"l":[{"g":"בטן","n":["פלאנק~*","פלאנק עם משקל~","כפיפות בטן*","כפיפות בטן בכבל"]}]},"zones":[100,120,140,160]}
"""
let timedDay = DayPlan.read(Data(timedPage.utf8))!
check(timedDay.names?.map(\.n) == ["מתח"] && timedDay.zones == [100, 120, 140, 160], "the names and the zones are read, and nonsense is left out")
let core = timedDay.cat!.items(timedDay.cat!.l[0])
check(core.map(\.n) == ["פלאנק", "פלאנק עם משקל", "כפיפות בטן", "כפיפות בטן בכבל"] && core.map(\.w) == [0, nil, 0, nil] && core.map(\.r) == [30, 30, 8, 8] && core.map(\.t) == [1, 1, nil, nil], "the marks of the list say body weight and time")
check(DayPlan.read(Data(timedPage.replacingOccurrences(of: "[100,120", with: "[130,120").utf8))?.zones == nil && DayPlan.read(Data(timedPage.replacingOccurrences(of: "\"r\":40", with: "\"r\":901").utf8)) == nil, "zones out of order are dropped, and 901 seconds are refused")
check([0, 90, 100, 101, 130, 161].map { zone($0, timedDay.zones) } == [nil, 1, 1, 2, 3, 5] && zone(120, nil) == nil, "the zone of a pulse")
var h = Session(timedDay, started: t0)
h.begin(now: t0)
h.startHold(now: t0)
check(h.holdFrom == at(5) && h.step == "0.0.2", "five seconds to get into place")
var tooSoon = h
tooSoon.stopHold(now: at(3))
check(tooSoon.holdFrom == nil && tooSoon.logs.isEmpty, "stopped before the count: nothing is logged")
h.holdOver(now: at(45))
check(h.logs == [SetLog(name: "פלאנק צידי עם משקולות", weight: 10, reps: 40, at: at(45), t: 1)] && h.restLeft(now: at(45)) == 60 && h.holdFrom == nil, "the goal was reached: it is logged, and the rest starts")
h.startHold(now: at(50))
check(h.holdFrom == nil, "no hold during the rest")
h.endRest(); h.startHold(now: at(110)); h.stopHold(now: at(110 + 5 + 22))
check(h.logs.last?.reps == 22 && h.index == 1 && h.asking == "פלאנק צידי עם משקולות" && h.askingTimed, "stopped early: what was held")
h.addSet()
check(h.index == 0 && h.reps == 40, "one more set has the whole goal again")
h.endRest(); h.finishSet(now: at(300))
check(h.logs.last?.reps == 40 && h.index == 1, "it can be logged with no clock too")
h.startHold(now: at(300)); check(h.holdFrom == nil, "an exercise by reps is not held")
let interrupted = h.plan[1].name
h.add(core[1])
check(h.exercise?.name == "פלאנק עם משקל" && h.choosing && h.exercise?.timed == true && h.restUntil != nil && h.lastAt == 0 && h.plan.count == 3, "an exercise is added, and it is the next one")
h.weight = 5; h.choosing = false; h.endRest()
for i in 0..<3 { h.finishSet(now: at(400 + Double(i))); h.endRest() }
check(h.exercise?.name == interrupted, "after it, the one that waited")
h.add(core[1])
check(h.plan.count == 3 && h.exercise?.name == "פלאנק עם משקל" && h.exercise?.sets == 4 && h.setsDone == 3, "the same one again is one more set, not a double")
h.go(2)
h.add(timedDay.names![0])
check(h.index == 2 && h.lastAt == 1 && h.weight == 0 && !h.choosing, "one that was done before comes with its weight")
check(copyable(h) && h.result?.sets.first == .init(n: "פלאנק צידי עם משקולות", w: 10, r: 40, t: 1), "it is saved and loaded, and the page is told that it is seconds")
let oldWord = #"{"plan":[{"name":"א","weight":10,"reps":8,"sets":2,"choose":false,"done":1}],"id":"x","day":"","sent":false,"rest":90,"logs":[],"started":0,"begun":true,"index":0,"weight":10,"reps":8,"effort":{},"restLength":90,"choosing":false,"skippedAsk":[]}"#
check((try? JSONDecoder().decode(Session.self, from: Data(oldWord.utf8)))?.setsDone == 1, "a workout that the version before kept goes on")
w = Session(timedDay, started: t0); w.begin(now: t0)
check(tell(.hold) && w.holdFrom != nil && !tell(.hold) && !tell(.numbers, reps: 60), "held from the iPhone, once")
let holding = Live.read(try JSONEncoder().encode(w.live(now: t0, pulse: 130, zones: timedDay.zones)))!
check(holding.hold == at(5) && holding.z == 3 && holding.now?.t == 1 && holding.change == "פלאנק צידי עם משקולות" && holding.drop == true, "the iPhone sees the hold, the zone and what can be changed")
check(tell(.cancel) && w.holdFrom == nil && w.logs.isEmpty && !tell(.cancel), "and can call it off")
check(tell(.numbers, reps: 300) && w.reps == 300 && !tell(.pick, 7), "five minutes are fine")
check(tell(.plus) && w.plan[0].sets == 3 && tell(.minus) && tell(.minus) && !tell(.minus) && w.plan[0].sets == 1, "sets from the iPhone, never less than one")
var bring = LiveCommand(act: .add, id: w.id, step: w.step, item: core[3])
check(w.obey(bring, now: t0) && w.exercise?.name == "כפיפות בטן בכבל" && !w.obey(.init(act: .add, id: w.id, step: w.step), now: t0), "an exercise from the iPhone")
bring.item?.r = 5000
bring.step = w.step
check(!w.obey(bring, now: t0), "but not one that makes no sense")

// Other equipment
let bench = "לחיצת חזה במכונה", bar = "לחיצת חזה עם מוט", hands = "לחיצת חזה עם משקולות יד"
let eqPage = #"{"v":1,"day":"2027-01-15","title":"A","kind":"strength","done":false,"rest":90,"ex":[{"n":"לחיצת חזה במכונה","w":60,"r":10,"s":3,"lw":57.5,"lr":12,"wu":[[30,8]]},{"n":"חתירה בכבל בישיבה","w":50,"r":10,"s":3}],"more":[{"id":"B","title":"B","ex":[{"n":"לחיצת חזה במכונה","w":60,"r":10,"s":3}]}],"eq":{"לחיצת חזה במכונה":[{"n":"לחיצת חזה עם מוט","w":50,"r":9,"s":3,"lw":50,"lr":9,"wu":[[25,8]]},{"n":"לחיצת חזה עם משקולות יד","w":null,"r":8,"s":3},{"n":"","w":1,"r":1,"s":1},{"n":"חתירה בכבל בישיבה","w":50,"r":10,"s":3}],"ריק":[]}}"#
let eqDay = DayPlan.read(Data(eqPage.utf8))!
check(eqDay.eq?[bench]?.count == 3 && eqDay.eq?["ריק"] == nil, "the equipment is read, and nonsense is left out")
check(DayPlan.read(Data(timedPage.utf8))?.eq == nil, "a page from before this has none")
var g = Session(eqDay, started: t0)
check(g.others.isEmpty, "nothing to change before the start")
g.begin(now: t0)
check(g.others.map(\.n) == [bar, hands], "other equipment, without what is in the workout already")
g.swap(bar)
check(g.exercise?.name == bar && g.warming && g.weight == 25 && g.plan.count == 2, "changed before the first set, with its own warm-up")
g.swap(bench); g.skipWarm()
check(g.exercise?.name == bench && g.weight == 60 && g.exercise?.usual == nil && g.others.map(\.n) == [bar, hands], "and back, as it was")
g.weight = 62.5
g.finishSet(now: t0)
check(!g.fresh, "the same exercise goes on")
g.swap(hands)
check(g.exercise?.name == hands && g.choosing && g.setsDone == 1 && g.exercise?.sets == 3 && g.restUntil != nil && g.fresh && g.asking == nil, "changed in the rest: two sets are left, the weight is to be chosen, no question")
check(g.others.map(\.n) == [bench, bar] && copyable(g), "the usual one is first in the list, and it is saved and loaded")
g.weight = 20; g.choosing = false; g.endRest(); g.finishSet(now: at(100)); g.endRest()
check(!g.fresh && g.setsDone == 2, "one set on it")
g.swap(bar); g.swap(hands)
check(g.weight == 20 && !g.choosing && g.exercise?.usual?.first?.name == bench, "what was used today comes back with its weight, and the usual one is still known")
g.swap(bench)
check(g.weight == 62.5, "the usual one too")
g.swap(hands); g.finishSet(now: at(200))
check(g.asking == hands && g.index == 1, "the question is about the last one that was done")
g.answer(.few); g.endNow()
check(g.result?.sets == [.init(n: bench, w: 62.5, r: 10, t: 0), .init(n: hands, w: 20, r: 8, t: 0, f: bench), .init(n: hands, w: 20, r: 8, t: 0, f: bench)] && g.result?.eff == [hands: 1], "the page is told what took the place of what")
check(g.others.isEmpty, "nothing to change after the end")
check(Session(eqDay.more![0], day: eqDay.day, rest: 90, started: t0, eq: eqDay.eq).eq?[bench] != nil, "a workout from the list has it too")
w = Session(eqDay, started: t0); w.begin(now: t0); w.skipWarm()
var change = LiveCommand(act: .swap, id: w.id, step: w.step, name: bar)
let beforeSwap = w.step
check(Live.read(try JSONEncoder().encode(w.live(now: t0, pulse: 0)))?.eq == [.init(n: bar, w: 50), .init(n: hands, w: nil)], "the iPhone sees the equipment")
check(w.obey(change, now: t0) && w.exercise?.name == bar && !w.obey(change, now: t0), "changed from the iPhone, once")
check(!tell(.done, step: beforeSwap) && w.logs.isEmpty, "a press from before the change does not count")
change.step = w.step; change.name = "משהו אחר"
check(!w.obey(change, now: t0), "only equipment from the list")
var both = eqDay; both.ex[0].wu = nil; both.ex[0].g = 1; both.ex[1].g = 1; both.eq?[bench]?[0].wu = nil
g = Session(both, started: t0); g.begin(now: t0); g.finishSet(now: t0)
g.finishSet(now: at(10)); g.endRest(); g.swap(bar)
check(g.pair?.at == 1 && g.pair?.then == "חתירה בכבל בישיבה" && g.place == "סיבוב 2 מתוך 3", "a superset stays a superset")

// Strava
var toStrava = h.result!
toStrava.detail = .init(start: t0.timeIntervalSince1970, secs: 420, title: "ליבה", cal: 80, at: [0, 5, 5, 11, 900], hr: [90, 95, 96, 999, 100])
let israel = TimeZone(identifier: "Asia/Jerusalem")!
let made = StravaFile.make(toStrava, zone: israel)!
check(made.start_time == "2027-01-15T08:00:00Z" && made.utc_offset == 7200 && made.elapsed_time == 420 && made.active_time == 420 && made.total_calories == 80, "when it was, by the clock here")
check(made.streams == .init(time: [0, 5], active: [true, true], heartrate: [90, 95]), "only pulses that make sense, each second once")
check(made.sets.count == h.logs.count && made.sets[0] == .init(exercise_type: "SIDE_PLANK", repetitions: nil, weight: 10, duration: 40), "seconds are a duration, not reps")
let bare = StravaFile.make(toStrava, zone: israel, way: .bare)!
let bareKeys = try JSONSerialization.jsonObject(with: JSONEncoder().encode(bare)) as! [String: Any]
check(Set(bareKeys.keys) == ["version", "start_time", "utc_offset", "elapsed_time", "creator", "sets"] && bare.sets == made.sets, "the simpler file has the same sets, and only what Strava must have")
let beats = StravaFile.make(toStrava, zone: israel, way: .pulse)!
let beatsJson = try JSONSerialization.jsonObject(with: JSONEncoder().encode(beats)) as! [String: Any]
check(Set(beatsJson.keys) == ["version", "start_time", "utc_offset", "elapsed_time", "creator", "sets", "streams"] && Set((beatsJson["streams"] as! [String: Any]).keys) == ["time", "heartrate"], "the second file has the pulse, and nothing else that is not a must")
check(beats.streams?.heartrate == made.streams?.heartrate && beats.streams?.time == made.streams?.time && made.streams?.active?.count == made.streams?.time.count && beats.sets == made.sets, "the same pulse and the same sets in both")
check(Set(StravaFile.Way.allCases.filter { $0 != .typed }.map(\.mark)).count == 3, "each file has a name of its own")
check(StravaFile.join([]) == nil && StravaFile.join(["400: a", "400: a", "400: b"]) == "400: a / 400: b", "every answer of Strava once")
check(StravaFile.Way.allCases == [.whole, .pulse, .bare, .typed] && StravaFile.Way.whole.note == nil && StravaFile.Way.typed.note != nil, "the whole file goes first, and the person is told when it went another way")
check(StravaFile.words(toStrava).hasPrefix("פלאנק צידי עם משקולות: 10 ק״ג, 40 שניות\n") && StravaFile.title(toStrava) == "ליבה", "the names stay in the words of TEEP")
check(StravaFile.make(h.result!) == nil && StravaFile.make(ran) == nil, "nothing to make with no time, or from a run")
for (n, k) in [("לחיצת חזה עם משקולות יד", "DUMBBELL_BENCH_PRESS"), ("פשיטת מרפקים בפולי עליון", "CABLE_TRICEPS_PUSHDOWN"), ("משיכה בפולי עליון", "LAT_PULLDOWN"), ("מתח", "PULL_UP_GENERIC"), ("הרמות רגליים בתלייה", "LEG_RAISE_GENERIC"), ("תלייה על מתח", "DEAD_HANG"),
               ("כפיפת מרפקים עם מוט W", "STANDING_EZ_BAR_BICEPS_CURL"), ("דדליפט רומני עם מוט", "BARBELL_ROMANIAN_DEADLIFT"), ("סקוואט במכונת סמית", "SMITH_MACHINE_SQUAT"), ("שכיבות סמיכה", "PUSH_UP_GENERIC"), ("פרפר הפוך במכונה", "LATERAL_RAISE_GENERIC"), ("משהו אחר", "TOTAL_BODY_GENERIC")] {
    check(StravaFile.kind(n) == k, "Strava: \(n)")
}
let no = Data(#"{"message":"Bad Request","errors":[{"resource":"Upload","field":"file","code":"invalid"}]}"#.utf8)
check(StravaFile.said(no, 400) == "400: Bad Request | Upload file invalid", "why Strava refused, in its own words")
check(StravaFile.said(Data(#"{"id_str":"1","status":"There was an error processing your activity.","error":"bad <a href='/x'>set</a>\n secret99"}"#.utf8), 201, hide: ["secret99"]) == "201: bad set *** | There was an error processing your activity.", "with no links and no keys in it")
check(StravaFile.said(Data("<html>".utf8), 413) == "413" && StravaFile.said(Data(("{\"message\":\"" + String(repeating: "a", count: 900) + "\"}").utf8), 400).count == 245, "an answer with no words, and a very long one")
check(StravaFile.goes(refused: false, asked: false) && !StravaFile.goes(refused: true, asked: false) && StravaFile.goes(refused: true, asked: true), "a refused workout is sent again only when asked")

// The morning
func night(_ a: Double, _ b: Double) -> DateInterval { DateInterval(start: at(a * 3600), end: at(b * 3600)) }
check(Morning.union([night(0, 3), night(2, 5), night(6, 7), night(6.2, 6.5)]) == 6 * 3600, "the same minute from two sources counts once")
check([1.0, 5.4, 5.5, 6.4, 6.5, 6.92, 9].map { Morning.quality($0 * 3600) } == [nil, "bad", "ok", "ok", "good", "good", "good"], "the night by its length")
check(Morning(day: "d", rhr: nil, asleep: 0) == nil && Morning(day: "d", rhr: 300, asleep: 0) == nil && Morning(day: "d", rhr: 51.6, asleep: 0)?.rhr == 52, "only numbers that make sense")
print(failed == 0 ? "ALL PASSED" : "\(failed) FAILED")
exit(failed == 0 ? 0 : 1)
