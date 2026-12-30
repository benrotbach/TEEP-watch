import Foundation

/// The workout as it is right now on the watch, for the screen of the iPhone.
struct Live: Codable, Equatable {
    struct Ex: Codable, Equatable {
        var n: String
        /// Sets done, sets planned, and the weight. No weight = it is still to be chosen.
        var d: Int
        var s: Int
        var w: Double?
        /// 1 = held for time.
        var t: Int? = nil
    }
    struct Done: Codable, Equatable {
        var w: Double
        var r: Int
        var t: Int? = nil
    }
    var v = 1
    var id: String
    /// When the watch wrote it. The newest one counts.
    var at: Date
    var step: String
    var started: Date
    var ex: [Ex]
    var index: Int
    var weight: Double
    var reps: Int
    var choosing: Bool
    var rest: Date?
    var length: Double
    /// The exercise that "how many reps were left" is asked about.
    var ask: String?
    /// The sets of this exercise so far.
    var did: [Done]
    /// The set before was of another exercise.
    var fresh: Bool
    var sets: Int
    var pulse: Int
    /// The pulse zone, 1 to 5.
    var z: Int? = nil
    /// Since when the exercise is held. A little ahead of now: time to get into place.
    var hold: Date? = nil
    /// The exercise in the question is held for time.
    var askT: Int? = nil
    /// The exercise that one more set or one set less is about, and whether one can be taken off.
    var change: String? = nil
    var drop: Bool? = nil
    /// 1 = a warm-up set waits now.
    var wm: Int? = nil
    /// Where we are, in words: which set, round or warm-up set.
    var at2: String? = nil
    /// What comes right after this set in a superset, with no rest.
    var then: String? = nil
    /// 1 = this exercise is part of a superset.
    var two: Int? = nil
    /// The title of the rest.
    var rn: String? = nil
    /// The exercise on the screen on other equipment. `u` = 1 for the usual one.
    struct Alt: Codable, Equatable { var n: String; var w: Double?; var u: Int? = nil }
    var eq: [Alt]? = nil

    var place: String { at2 ?? "סט \((now?.d ?? 0) + 1) מתוך \(now?.s ?? 0)" }

    var over: Bool { !ex.indices.contains(index) }
    var now: Ex? { over ? nil : ex[index] }
    /// What comes after this exercise, the same way the watch goes on.
    var next: Ex? {
        guard !over else { return nil }
        let order = Array(ex.dropFirst(index + 1)) + Array(ex.prefix(index))
        return order.first { $0.d < $0.s }
    }
    func left(_ t: Date) -> Double { max(0, rest?.timeIntervalSince(t) ?? 0) }

    static func read(_ d: Data) -> Live? {
        guard d.count < 60_000, let l = try? JSONDecoder().decode(Live.self, from: d), l.v == 1, l.index >= 0, l.ex.count <= 60 else { return nil }
        return l
    }
}

/// One press on the iPhone. The watch leads the workout, so it decides whether the press still fits.
struct LiveCommand: Codable, Equatable {
    enum Act: String, Codable { case look, done, numbers, pick, more, skip, effort, hold, cancel, plus, minus, add, cool, split, swap }
    var act: Act
    var id = ""
    var step = ""
    /// The place of the exercise for "pick", or the answer for "effort".
    var value: Int? = nil
    var weight: Double? = nil
    var reps: Int? = nil
    /// The exercise for "add".
    var item: DayPlan.Item? = nil
    /// The name for "swap".
    var name: String? = nil
}

/// The weights TEEP uses: 0 (body weight), 2 to 10 in steps of 2, then steps of 2.5.
enum Ladder {
    static let all: [Double] = [0, 2, 4, 6, 8, 10] + stride(from: 12.5, through: 300, by: 2.5)
    static func rung(_ w: Double) -> Int {
        all.indices.min { abs(all[$0] - w) < abs(all[$1] - w) } ?? 0
    }
}

func clockText(_ seconds: TimeInterval) -> String {
    let s = Int(seconds.rounded(.up))
    return String(format: "%d:%02d", s / 60, s % 60)
}

/// In which of the five zones the pulse is.
func zone(_ pulse: Int, _ tops: [Int]?) -> Int? {
    guard pulse > 0, let tops, tops.count == 4 else { return nil }
    return 1 + tops.filter { pulse > $0 }.count
}

func amountText(_ r: Int, _ timed: Bool) -> String { timed ? "\(r) שניות" : "\(r) חזרות" }

func weightText(_ w: Double) -> String {
    w == w.rounded() ? String(Int(w)) : String(format: "%.1f", w)
}
