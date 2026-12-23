import Foundation

var failed = 0
func check(_ ok: Bool, _ what: String) { print(ok ? "ok   " + what : "FAIL " + what); if !ok { failed += 1 } }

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
check(back.day == "2026-12-20" && back.sets.count == 3 && back.sets[0] == .init(n: "סקוואט במכונת סמית", w: 40, r: 8) && back.eff == ["סקוואט במכונת סמית": 3], "the result carries day, sets and answers")
check(Session(day, started: t0).result == nil, "nothing to send when no set was done")
check(Session(plan: Session.sample, started: t0).day.isEmpty, "the invented workout is never sent")
for (what, bad) in [("another version", fromPage.replacingOccurrences(of: "\"v\":1", with: "\"v\":2")), ("negative weight", fromPage.replacingOccurrences(of: "\"w\":60", with: "\"w\":-60")), ("not JSON", "hello")] {
    check(DayPlan.read(Data(bad.utf8)) == nil, "refused: " + what)
}
var tz = Calendar(identifier: .gregorian); tz.timeZone = TimeZone(identifier: "Asia/Jerusalem")!
check(dayText(Date(timeIntervalSince1970: 1_798_063_200), tz) == "2026-12-24", "the day goes by the local clock")
print(failed == 0 ? "ALL PASSED" : "\(failed) FAILED")
exit(failed == 0 ? 0 : 1)
