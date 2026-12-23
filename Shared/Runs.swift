import Foundation

/// A run that Apple Health already has, for example from the Workout app of the watch.
struct HealthRun: Codable, Equatable {
    var id: String
    /// The start by the clock of this phone, the way the page writes it: 2026-01-31T07:05:00.
    var at: String
    /// Meters and seconds, without the pauses.
    var m: Double
    var t: Double
    var hr: Int?
    var top: Int?

    /// Nothing when the numbers make no sense, as in a run that was started by mistake.
    init?(id: UUID, start: Date, meters: Double, seconds: Double, pulse: Double?, top: Double?, calendar: Calendar = .current) {
        guard (200...120_000).contains(meters), (60...86_400).contains(seconds) else { return nil }
        self.id = String(id.uuidString.lowercased().filter { $0 != "-" }.prefix(24))
        let p = calendar.dateComponents([.hour, .minute, .second], from: start)
        at = dayText(start, calendar) + String(format: "T%02d:%02d:%02d", p.hour ?? 0, p.minute ?? 0, p.second ?? 0)
        m = meters.rounded()
        t = seconds.rounded()
        func fine(_ x: Double?) -> Int? { x.flatMap { (30...250).contains($0) ? Int($0.rounded()) : nil } }
        hr = fine(pulse)
        self.top = fine(top)
    }

    /// The runs of TEEP itself come from the watch, with their steps. They are not taken from Health a second time.
    static func ours(_ source: String) -> Bool { source == "com.teepapp.teep" || source.hasPrefix("com.teepapp.teep.") }
}

struct HealthRuns: Codable, Equatable {
    var v = 1
    var runs: [HealthRun]
}
