import SwiftUI

/// The trial of counting repetitions: how often the watch was right, and one file that the person may send.
struct RepsCard: View {
    @State private var all: [RepTry] = []
    @State private var file: URL?
    @State private var sure = false

    var body: some View {
        // the place is always there, so that the files are looked for
        VStack(alignment: .leading, spacing: 12) {
            if !all.isEmpty {
                Text("ניסוי: ספירת חזרות").font(.title2.weight(.heavy))
                Text(line).foregroundStyle(LockCard.dim)
                if let file {
                    ShareLink(item: file) { wide("לשלוח את נתוני הניסוי") }.buttonStyle(.plain)
                    Text("בקובץ: שמות התרגילים, המשקלים, החזרות ותנועת היד בכל סט. הוא נשאר באייפון עד ששולחים אותו.").font(.subheadline).foregroundStyle(LockCard.dim)
                }
                Button { if sure { clear() } else { sure = true } } label: { wide(sure ? "ללחוץ שוב כדי למחוק" : "למחוק את נתוני הניסוי") }.buttonStyle(.plain)
            }
        }
        .task { await load() }
    }

    private var line: String {
        let right = all.filter { $0.c == $0.r }.count, near = all.filter { t in t.c.map { abs($0 - t.r) == 1 } ?? false }.count, none = all.filter { $0.c == nil }.count
        return "נשמרו \(all.count) סטים. ספירה מדויקת: \(right). טעות של חזרה אחת: \(near). טעות גדולה יותר: \(all.count - right - near - none). לא נספרו: \(none)."
    }

    private func load() async {
        #if DEBUG
        if ProcessInfo.processInfo.environment["TEEP_LIVE"] == "stravaon" {
            all = (0..<12).map { RepTry(id: "x", at: $0 + 1, n: "חתירה", w: 40, r: 10, c: $0 < 8 ? 10 : $0 < 10 ? 9 : $0 == 10 ? 6 : nil, sure: 0.8, d: Data()) }
            file = URL.temporaryDirectory.appending(path: "x.json")
            return
        }
        #endif
        let (l, f) = await Task.detached { () -> ([RepTry], URL?) in
            let l = RepBox.files.compactMap(RepBox.read)
            let f = URL.temporaryDirectory.appending(path: "TEEP-reps-\(dayText(Date())).json")
            guard !l.isEmpty, let d = try? JSONEncoder().encode(l), (try? d.write(to: f, options: .atomic)) != nil else { return (l, nil) }
            return (l, f)
        }.value
        all = l
        file = f
    }

    private func clear() {
        for f in RepBox.files { try? FileManager.default.removeItem(at: f) }
        if let file { try? FileManager.default.removeItem(at: file) }
        all = []
        file = nil
        sure = false
    }

    private func wide(_ t: String) -> some View {
        Text(t).font(.headline).frame(maxWidth: .infinity, minHeight: 52).overlay(Rectangle().strokeBorder(LockCard.dim, lineWidth: 1)).contentShape(Rectangle())
    }
}
