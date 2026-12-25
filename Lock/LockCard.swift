import ActivityKit
import SwiftUI

/// The workout on the locked screen of the iPhone. The clocks run by themselves, so a new word is needed only when something changes.
struct LockKind: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        enum Mode: String, Codable { case begin, set, rest, hold, over }
        var mode: Mode
        var name: String
        /// "סט 2 מתוך 3 · 60 ק״ג · 10 חזרות"
        var line: String
        /// What the clock counts: the end of the rest, or the time that something is held.
        var from: Date?
        var until: Date?
        var pulse = 0
        var zone: Int?
    }
    var started: Date
}

struct LockCard: View {
    let started: Date
    let s: LockKind.ContentState

    static let ink = Color(red: 13 / 255, green: 12 / 255, blue: 10 / 255)
    static let paper = Color(red: 239 / 255, green: 235 / 255, blue: 224 / 255)
    static let lime = Color(red: 215 / 255, green: 1, blue: 46 / 255)
    static let dim = Color(red: 189 / 255, green: 184 / 255, blue: 171 / 255)
    static func zoneColor(_ z: Int?) -> Color {
        switch z {
        case 1: return Color(red: 110 / 255, green: 180 / 255, blue: 1)
        case 2: return Color(red: 95 / 255, green: 215 / 255, blue: 130 / 255)
        case 3: return Color(red: 1, green: 214 / 255, blue: 70 / 255)
        case 4: return Color(red: 1, green: 150 / 255, blue: 60 / 255)
        case 5: return Color(red: 1, green: 105 / 255, blue: 97 / 255)
        default: return lime
        }
    }

    private var head: String {
        switch s.mode {
        case .begin, .set: return "עכשיו"
        case .rest: return "מנוחה, ואז"
        case .hold: return "מחזיקים"
        case .over: return "כל הכבוד"
        }
    }

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text(head).font(.subheadline.weight(.heavy)).foregroundStyle(LockCard.lime)
                Text(s.name).font(.title3.weight(.heavy)).lineLimit(2).minimumScaleFactor(0.7)
                Text(s.line).font(.subheadline).foregroundStyle(LockCard.dim).lineLimit(1).minimumScaleFactor(0.7)
                if s.pulse > 0, s.mode != .over { LockPulse(s: s).font(.subheadline.weight(.semibold)) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if s.mode != .over { LockClock(started: started, s: s).font(.system(size: 40, weight: .heavy)).frame(maxWidth: 120) }
        }
        .padding(16)
        .foregroundStyle(LockCard.paper)
        .environment(\.layoutDirection, .rightToLeft)
    }
}

struct LockPulse: View {
    let s: LockKind.ContentState
    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "heart.fill").foregroundStyle(LockCard.zoneColor(s.zone))
            Text(String(s.pulse)).monospacedDigit()
            if let z = s.zone { Text("אזור \(z)").foregroundStyle(LockCard.zoneColor(z)) }
        }
    }
}

/// Down to the end of a rest, or up from the start of the workout.
struct LockClock: View {
    let started: Date
    let s: LockKind.ContentState
    var body: some View {
        Group {
            if let a = s.from, let b = s.until, a < b { Text(timerInterval: a...b, countsDown: true) } else { Text(started, style: .timer) }
        }
        .monospacedDigit().multilineTextAlignment(.center).lineLimit(1).minimumScaleFactor(0.5)
    }
}
