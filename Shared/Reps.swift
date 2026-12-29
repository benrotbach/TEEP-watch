import Foundation

/// Counts the repetitions of a set from the movement of the wrist. No screen and no sensor here, so it is tested on its own.
/// `g` = where down is, `a` = the push of the hand, each as x, y, z, in g, `hz` times a second.
enum RepCount {
    static let hz = 25.0
    struct Found: Equatable {
        /// Nil = nothing that looks like repetitions.
        var reps: Int?
        /// How even the movement was, 0...1.
        var sure: Double
    }

    static func count(g: [[Double]], a: [[Double]]) -> Found {
        guard g.count == 3, a.count == 3, let n = g.first?.count, n > Int(hz * 3), (g + a).allSatisfy({ $0.count == n }) else { return Found(reps: nil, sure: 0) }
        // the turn of the wrist goes once there and back in each repetition. The push is only for exercises where the wrist does not turn
        let turn = best(g, 11, 0.10), push = best(a, 9, 0.05)
        let r = turn.reps >= 3 && turn.even >= 0.6 ? turn : push.even > turn.even ? push : turn
        return Found(reps: r.reps >= 3 && r.even >= 0.6 ? r.reps : nil, sure: (r.even * 100).rounded() / 100)
    }

    private struct Run { var score = 0.0, reps = 0, even = 0.0, size = 0.0 }
    private struct Swing { var size: Double, at: Double }

    private static func best(_ raw: [[Double]], _ width: Int, _ floor: Double) -> Run {
        let l = raw.map { smooth(smooth($0, width), width) }
        var b = Run()
        for x in [main(l)] + l {
            let range = (x.max() ?? 0) - (x.min() ?? 0)
            var h = floor * 0.6
            while h < range * 0.6 {
                let r = longest(swings(x, h))
                if r.score > b.score, r.size >= floor { b = r }
                h *= 1.35
            }
        }
        return b
    }

    static func smooth(_ x: [Double], _ width: Int) -> [Double] {
        var sum = [0.0]
        for v in x { sum.append(sum.last! + v) }
        let h = width / 2
        return x.indices.map { i in
            let to = min(x.count, i + h + 1), from = max(0, i - h)
            return (sum[to] - sum[from]) / Double(to - from)
        }
    }

    /// The three directions as one: along the line in which it moves the most.
    private static func main(_ c: [[Double]]) -> [Double] {
        let n = c[0].count, mean = c.map { $0.reduce(0, +) / Double(n) }
        var m = [[Double]](repeating: [0, 0, 0], count: 3)
        for i in 0..<3 { for j in 0..<3 { var s = 0.0; for k in 0..<n { s += (c[i][k] - mean[i]) * (c[j][k] - mean[j]) }; m[i][j] = s } }
        var v = [1, 0.7, 0.4]
        for _ in 0..<30 {
            let w = m.map { $0[0] * v[0] + $0[1] * v[1] + $0[2] * v[2] }
            let q = (w[0] * w[0] + w[1] * w[1] + w[2] * w[2]).squareRoot()
            if q > 0 { v = w.map { $0 / q } }
        }
        return (0..<n).map { v[0] * c[0][$0] + v[1] * c[1][$0] + v[2] * c[2][$0] }
    }

    /// Every move that goes back by more than `h`: how big, and when it was in its middle.
    private static func swings(_ x: [Double], _ h: Double) -> [Swing] {
        var ends: [Int] = [], lo = 0, hi = 0, way = 0
        for (i, v) in x.enumerated() {
            if v < x[lo] { lo = i }
            if v > x[hi] { hi = i }
            if way >= 0, x[hi] - v > h { ends.append(hi); way = -1; lo = i } else if way <= 0, v - x[lo] > h { ends.append(lo); way = 1; hi = i }
        }
        if way != 0 { ends.append(way > 0 ? hi : lo) }
        return zip(ends, ends.dropFirst()).map { a, b in
            let mid = (x[a] + x[b]) / 2, up = x[b] > x[a]
            var j = a
            while j < b, up ? x[j] < mid : x[j] > mid { j += 1 }
            return Swing(size: abs(x[b] - x[a]), at: Double(j) / hz)
        }
    }

    private static func uneven(_ l: ArraySlice<Double>) -> Double {
        let m = l.reduce(0, +) / Double(l.count)
        return m > 0 ? (l.reduce(0) { $0 + ($1 - m) * ($1 - m) } / Double(l.count)).squareRoot() / m : 9
    }

    /// The part of the set where the moves are of one size and one pace. Taking the weight and putting it down stay outside.
    private static func longest(_ s: [Swing]) -> Run {
        var b = Run(), seen = Set<Int>()
        for ref in s {
            let fits = { (i: Int) in (0.7 * ref.size...1.4 * ref.size).contains(s[i].size) }
            var i = 0
            while i < s.count {
                guard fits(i) else { i += 1; continue }
                var j = i
                while j < s.count, fits(j) { j += 1 }
                defer { i = j }
                guard seen.insert(i * 100_000 + j).inserted, j - i >= 4 else { continue }
                let pace = (i..<j - 2).map { s[$0 + 2].at - s[$0].at }
                let middle = pace.sorted()[(pace.count - 1) / 2]
                let fine = pace.map { (0.8...9).contains($0) && $0 >= 0.5 * middle && $0 <= 2 * middle }
                var k = 0
                while k < fine.count {
                    guard fine[k] else { k += 1; continue }
                    var e = k
                    while e < fine.count, fine[e] { e += 1 }
                    let sizes = s[(i + k)..<(i + e + 2)].map(\.size)
                    if sizes.count >= 4 {
                        let even = 1 / (1 + uneven(sizes[...]) + uneven(pace[k..<e])), size = sizes.reduce(0, +) / Double(sizes.count)
                        let score = even * even * Double(sizes.count) * size
                        // one side of the first or the last repetition is often lost in taking the weight
                        if score > b.score { b = Run(score: score, reps: (sizes.count + 1) / 2, even: even, size: size) }
                    }
                    k = e
                }
            }
        }
        return b
    }
}

/// One set of the trial: what the person logged, what the watch counted, and the movement itself, so that the counting can be improved.
struct RepTry: Codable, Equatable {
    var v = 1
    /// The workout.
    var id: String
    /// Seconds since 1970, when the set was over.
    var at: Int
    var n: String
    var w: Double
    /// Logged by the person, and counted by the watch.
    var r: Int
    var c: Int?
    var sure: Double
    var hz = Int(RepCount.hz)
    /// Six numbers for every moment, two bytes each: g x, y, z and a x, y, z, in 1/2000 g.
    var d: Data

    static func pack(g: [[Double]], a: [[Double]]) -> Data {
        var out = Data()
        for i in g[0].indices { for c in g + a {
            let v = UInt16(bitPattern: Int16(max(-32_000, min(32_000, (c[i] * 2000).rounded()))))
            out.append(UInt8(v & 255)); out.append(UInt8(v >> 8))
        } }
        return out
    }
    var moves: (g: [[Double]], a: [[Double]]) {
        var c = [[Double]](repeating: [], count: 6)
        let b = [UInt8](d)
        for i in stride(from: 0, to: b.count - 11, by: 12) { for k in 0..<6 {
            c[k].append(Double(Int16(bitPattern: UInt16(b[i + 2 * k]) | UInt16(b[i + 2 * k + 1]) << 8)) / 2000)
        } }
        return (Array(c[0..<3]), Array(c[3..<6]))
    }
}

/// The sets of the trial, one small file each. The same on the watch, until they reach the iPhone, and on the iPhone, until the person deletes them.
enum RepBox {
    static let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("reps")
    static let most = 300
    static var files: [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == "json" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }
    static func save(_ t: RepTry) {
        guard let d = try? JSONEncoder().encode(t) else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? d.write(to: folder.appendingPathComponent("\(t.at).json"), options: .atomic)
        for old in files.dropLast(most) { try? FileManager.default.removeItem(at: old) }
    }
    static func read(_ u: URL) -> RepTry? { (try? Data(contentsOf: u)).flatMap(read) }
    static func read(_ d: Data) -> RepTry? {
        guard d.count < 400_000, let t = try? JSONDecoder().decode(RepTry.self, from: d), t.v == 1, t.at > 0, (1...900).contains(t.r) else { return nil }
        return t
    }
}
