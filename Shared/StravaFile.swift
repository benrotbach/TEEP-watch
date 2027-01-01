import Foundation

/// A workout in the words of Strava: its own JSON file for strength workouts, with every set.
enum StravaFile {
    struct File: Codable, Equatable {
        struct Maker: Codable, Equatable { var name: String }
        struct Streams: Codable, Equatable {
            var time: [Int]
            var active: [Bool]? = nil
            var heartrate: [Int]
        }
        struct One: Codable, Equatable {
            var exercise_type: String
            var repetitions: Int?
            var weight: Double?
            var duration: Int?
        }
        var version = "1.0"
        var start_time: String
        var utc_offset: Int
        var elapsed_time: Int
        var active_time: Int?
        var total_calories: Int?
        var creator = Maker(name: "TEEP")
        var streams: Streams?
        var sets: [One]
    }

    /// Strava sometimes refuses a file and does not say what is wrong in it. Then the workout goes in a simpler way, one after the other.
    enum Way: Int, CaseIterable {
        /// Everything, with the pulse.
        case whole
        /// The fields that Strava must have, and the pulse. No calories, and nothing else that it may refuse.
        case pulse
        /// The same exercises and sets, with only the fields that Strava must have.
        case bare
        /// An activity that was typed in. The exercises are in its description.
        case typed

        /// What the person is told when it went this way.
        var note: String? {
            switch self {
            case .whole: return nil
            case .pulse: return "עם הדופק, בלי הקלוריות"
            case .bare: return "בלי הדופק, כי סטרווה לא קיבלה את הקובץ המלא"
            case .typed: return "כפעילות רגילה, והתרגילים כתובים בתיאור"
            }
        }

        /// The end of the name of the file, so that Strava does not take one way for another.
        var mark: String {
            switch self {
            case .pulse: return "-p"
            case .bare: return "-b"
            case .whole, .typed: return ""
            }
        }
    }

    static func make(_ r: WorkoutResult, zone: TimeZone = .current, way: Way = .whole) -> File? {
        guard !r.sets.isEmpty, let d = r.detail, d.secs > 0 else { return nil }
        let start = Date(timeIntervalSince1970: d.start.rounded())
        var streams: File.Streams?
        let whole = way == .whole
        if whole || way == .pulse, let at = d.at, let hr = d.hr, at.count == hr.count {
            var time: [Int] = [], beats: [Int] = []
            for (t, b) in zip(at, hr) where t >= 0 && t <= d.secs && t > (time.last ?? -1) && (30...250).contains(b) { time.append(t); beats.append(b) }
            if time.count > 1 { streams = .init(time: time, active: whole ? time.map { _ in true } : nil, heartrate: beats) }
        }
        return File(start_time: local(start, TimeZone(secondsFromGMT: 0)!, "yyyy-MM-dd'T'HH:mm:ss'Z'"), utc_offset: zone.secondsFromGMT(for: start), elapsed_time: d.secs, active_time: whole ? d.secs : nil,
                    total_calories: whole ? d.cal.flatMap { $0 > 0 ? $0 : nil } : nil, streams: streams,
                    sets: r.sets.map { s in
                        .init(exercise_type: kind(s.n), repetitions: s.t == 1 ? nil : s.r, weight: s.w > 0 ? s.w : nil, duration: s.t == 1 ? s.r : nil)
                    })
    }

    static func local(_ d: Date, _ zone: TimeZone, _ format: String) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = zone
        f.dateFormat = format
        return f.string(from: d)
    }

    static func title(_ r: WorkoutResult) -> String {
        if let t = r.detail?.title, !t.isEmpty { return t }
        return r.run == nil ? "אימון כוח" : "ריצה"
    }

    /// The names as they are in TEEP, because Strava knows only its own.
    static func words(_ r: WorkoutResult) -> String {
        if let run = r.run { return run.laps.map { "\($0.n): \(metersText($0.m)), \(clockText($0.t))" }.joined(separator: "\n") }
        var rows: [(String, String, Int)] = []
        for s in r.sets {
            let text = (s.w > 0 ? "\(weightText(s.w)) ק״ג, " : "") + amountText(s.r, s.t == 1)
            if let l = rows.last, l.0 == s.n, l.1 == text { rows[rows.count - 1].2 += 1 } else { rows.append((s.n, text, 1)) }
        }
        return rows.map { "\($0.0): \($0.1)" + ($0.2 > 1 ? ", \($0.2) סטים" : "") }.joined(separator: "\n")
    }

    /// What Strava itself answered, in its own words: the number and every explanation in it. Short, on one line, and never with a key in it.
    static func said(_ d: Data, _ code: Int, hide: [String] = []) -> String {
        var parts: [String] = []
        if let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] {
            for k in ["message", "error", "status"] { if let t = o[k] as? String, !t.isEmpty, !parts.contains(t) { parts.append(t) } }
            for e in (o["errors"] as? [[String: Any]] ?? []).prefix(5) {
                let t = ["resource", "field", "code"].compactMap { e[$0] as? String }.filter { !$0.isEmpty }.joined(separator: " ")
                if !t.isEmpty { parts.append(t) }
            }
        }
        var text = parts.joined(separator: " | ")
        for h in hide where h.count > 5 { text = text.replacingOccurrences(of: h, with: "***") }
        text = text.replacingOccurrences(of: "<[^>]*>", with: "", options: .regularExpression)
        text = text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        return "\(code)" + (text.isEmpty ? "" : ": " + String(text.prefix(240)))
    }

    /// The answers about all the ways that were refused, each one once.
    static func join(_ said: [String]) -> String? {
        var l: [String] = []
        for s in said where !l.contains(s) { l.append(s) }
        return l.isEmpty ? nil : l.joined(separator: " / ")
    }

    /// Does a workout that waits go out now? One that Strava refused goes only when the person asks.
    static func goes(refused: Bool, asked: Bool) -> Bool { asked || !refused }

    /// The closest exercise that Strava has. A name that says nothing to it becomes a whole body exercise.
    static func kind(_ name: String) -> String {
        let n = name.lowercased()
        func has(_ l: String...) -> Bool { l.contains { n.contains($0) } }
        func word(_ w: String) -> Bool { n.split(whereSeparator: { !$0.isLetter }).contains { $0 == w } }
        let bar = has("מוט"), hand = has("משקולת", "משקולות"), cable = has("כבל", "פולי", "קרוס"), machine = has("מכונה")
        if has("פלאנק", "plank") { return has("צידי", "צדי", "side") ? "SIDE_PLANK" : "PLANK_GENERIC" }
        if has("הרמת רגליים", "הרמות רגליים", "הרמות ברכיים", "הרמת ברכיים") { return "LEG_RAISE_GENERIC" }
        if has("תלייה", "dead hang") { return "DEAD_HANG" }
        if has("ישיבת קיר", "wall sit") { return "WALL_SIT" }
        if has("איכר", "farmer") { return "FARMERS_CARRY" }
        if has("שכיבות סמיכה", "שכיבת סמיכה", "push up", "pushup") { return "PUSH_UP_GENERIC" }
        if has("פרפר הפוך") { return "LATERAL_RAISE_GENERIC" }
        if has("פרפר", "קרוס אובר") { return hand ? "DUMBBELL_FLYE" : machine ? "PEC_DECK_BUTTERFLY" : "FLYE_GENERIC" }
        if has("לחיצת חזה", "bench press") { return hand ? "DUMBBELL_BENCH_PRESS" : bar ? "BARBELL_BENCH_PRESS" : machine ? "MACHINE_CHEST_PRESS" : "BENCH_PRESS_GENERIC" }
        if has("לחיצת כתפיים") { return hand ? "OVERHEAD_DUMBBELL_PRESS" : bar ? "STANDING_BARBELL_PRESS" : machine ? "MACHINE_SEATED_SHOULDER_PRESS" : "SHOULDER_PRESS_GENERIC" }
        if has("לחיצת רגליים") { return "MACHINE_LEG_PRESS" }
        if has("פשיטת ברכיים", "פשיטה ברכיים") { return "MACHINE_LEG_EXTENSION" }
        if has("כפיפת ברכיים") { return "LEG_CURL_GENERIC" }
        if has("ארנולד") { return "OVERHEAD_DUMBBELL_PRESS" }
        if has("לחיצה צרפתית", "קיקבק עם") { return "TRICEPS_EXTENSION_GENERIC" }
        if has("ריכוז", "כף היד") { return "CURL_GENERIC" }
        if has("פולאובר בכבל") { return "LAT_PULLDOWN" }
        if has("פייס פול") { return "ROW_GENERIC" }
        if has("פטיש") { return "DUMBBELL_HAMMER_CURL" }
        if has("פשיטת מרפקים", "יד אחורית", "triceps") { return has("מעל הראש") && hand ? "OVERHEAD_DUMBBELL_TRICEPS_EXTENSION" : cable ? "CABLE_TRICEPS_PUSHDOWN" : "TRICEPS_EXTENSION_GENERIC" }
        if has("כפיפת מרפקים", "יד קדמית", "biceps") { return bar && word("w") ? "STANDING_EZ_BAR_BICEPS_CURL" : bar ? "BARBELL_BICEPS_CURL" : cable ? "CABLE_BICEPS_CURL" : hand ? "STANDING_DUMBBELL_BICEPS_CURL" : "CURL_GENERIC" }
        if has("חתירה") { return cable ? "SEATED_CABLE_ROW" : bar ? "BENT_OVER_BARBELL_ROW" : hand ? "DUMBBELL_ROW" : machine ? "MACHINE_SEATED_ROW" : "ROW_GENERIC" }
        if has("פולי עליון") { return "LAT_PULLDOWN" }
        if word("מתח") { return "PULL_UP_GENERIC" }
        if has("כפיפת כתפיים", "הרמה קדמית", "ידיים לפנים") { return "FRONT_RAISE" }
        if has("הרחקת כתפיים", "הרחקת זרועות", "הרחקה") { return cable ? "CABLE_LATERAL_RAISE" : "LATERAL_RAISE_GENERIC" }
        if has("משיכת כתפיים", "shrug") { return "SHRUG_GENERIC" }
        if has("סקוואט", "squat") { return has("סמית") ? "SMITH_MACHINE_SQUAT" : bar ? "BARBELL_BACK_SQUAT" : hand ? "GOBLET_SQUAT" : "SQUAT_GENERIC" }
        if has("דדליפט", "deadlift") { return !has("רומני") ? "DEADLIFT_GENERIC" : bar ? "BARBELL_ROMANIAN_DEADLIFT" : hand ? "DUMBBELL_ROMANIAN_DEADLIFTS" : "ROMANIAN_DEADLIFTS" }
        if has("מכרע", "עלייה על ספסל", "lunge") { return hand ? "DUMBBELL_WALKING_LUNGES" : "LUNGE_GENERIC" }
        if has("תאומים", "עקבים") { return "CALF_RAISE_GENERIC" }
        if has("הרמת אגן", "היפ תראסט", "גשר ישבן") { return "HIP_THRUST" }
        if has("מקבילים") { return "BODY_WEIGHT_DIP" }
        if has("כפיפות בטן", "כפיפת בטן") { return "CRUNCH" }
        if has("פשיטת גב", "גב תחתון", "גוד מורנינג", "סופרמן") { return "HYPEREXTENSION_GENERIC" }
        if has("בטן", "הולו", "פאלוף", "פיתול", "דד באג", "בירד דוג", "אופניים בשכיבה", "מטפס הרים") || word("אפ") { return "CORE_GENERIC" }
        if has("ברפי", "קפיצה בחבל", "חבלי קרב", "מזחלת") { return "CARDIO_GENERIC" }
        return "TOTAL_BODY_GENERIC"
    }
}
