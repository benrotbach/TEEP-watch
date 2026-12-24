import Foundation

/// The workout as it is right now on the watch, for the screen of the iPhone.
struct Live: Codable, Equatable {
    struct Ex: Codable, Equatable {
        var n: String
        /// Sets done, sets planned, and the weight. No weight = it is still to be chosen.
        var d: Int
        var s: Int
        var w: Double?
    }
    struct Done: Codable, Equatable {
        var w: Double
        var r: Int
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

    var over: Bool { !ex.indices.contains(index) }
    var now: Ex? { over ? nil : ex[index] }
    /// What comes after this exercise, the same way the watch goes on.
    var next: Ex? {
        guard !over else { return nil }
        return (ex.indices.dropFirst(index + 1) + ex.indices.prefix(index)).first { ex[$0].d < ex[$0].s }.map { ex[$0] }
    }
    func left(_ t: Date) -> Double { max(0, rest?.timeIntervalSince(t) ?? 0) }

    static func read(_ d: Data) -> Live? {
        guard d.count < 60_000, let l = try? JSONDecoder().decode(Live.self, from: d), l.v == 1, l.index >= 0, l.ex.count <= 60 else { return nil }
        return l
    }
}

/// One press on the iPhone. The watch leads the workout, so it decides whether the press still fits.
struct LiveCommand: Codable, Equatable {
    enum Act: String, Codable { case look, done, numbers, pick, more, skip, effort }
    var act: Act
    var id = ""
    var step = ""
    /// The place of the exercise for "pick", or the answer for "effort".
    var value: Int? = nil
    var weight: Double? = nil
    var reps: Int? = nil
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

func weightText(_ w: Double) -> String {
    w == w.rounded() ? String(Int(w)) : String(format: "%.1f", w)
}
