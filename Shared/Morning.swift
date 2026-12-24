import Foundation

/// The morning numbers for the TEEP page: resting pulse, and how the night was.
struct Morning: Codable, Equatable {
    var day: String
    var rhr: Int?
    /// "good", "ok" or "bad", the words of TEEP.
    var sleep: String?

    init?(day: String, rhr: Double?, asleep: TimeInterval) {
        self.day = day
        self.rhr = rhr.map { Int($0.rounded()) }.flatMap { (30...120).contains($0) ? $0 : nil }
        sleep = Morning.quality(asleep)
        if self.rhr == nil && sleep == nil { return nil }
    }

    /// By length only: six and a half hours and more is good, less than five and a half is bad. Under two hours the watch was probably not worn.
    static func quality(_ s: TimeInterval) -> String? {
        let h = s / 3600
        if h < 2 { return nil }
        return h >= 6.5 ? "good" : h >= 5.5 ? "ok" : "bad"
    }

    /// Time asleep, where the same minute from two sources counts once.
    static func union(_ l: [DateInterval]) -> TimeInterval {
        var sum = 0.0, end = Date.distantPast
        for i in l.sorted(by: { $0.start < $1.start }) where i.end > end {
            sum += i.end.timeIntervalSince(max(i.start, end))
            end = i.end
        }
        return sum
    }
}
