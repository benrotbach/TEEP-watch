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
print(failed == 0 ? "ALL PASSED" : "\(failed) FAILED")
exit(failed == 0 ? 0 : 1)
