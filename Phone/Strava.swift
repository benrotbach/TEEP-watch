import AuthenticationServices
import Security
import SwiftUI

/// Sends workouts of the watch to the person's own Strava, straight from this iPhone. Nothing is read from Strava.
/// The keys are typed by the person and stay in the keychain of this iPhone.
@MainActor
final class Strava: NSObject, ObservableObject {
    static let shared = Strava()

    struct Keys: Codable, Equatable {
        var id: String
        var secret: String
        var access = ""
        var refresh = ""
        var expires = 0.0
        var ready: Bool { !refresh.isEmpty }
    }
    struct Sent: Codable, Identifiable, Equatable {
        enum State: String, Codable { case waiting, working, done, failed }
        var id: String
        var title: String
        var day: String
        var state: State
        var note: String?
        /// Strava's own words about it.
        var said: String?
        /// Strava did not want it. It stays on this iPhone, and goes again only when the person asks.
        var refused: Bool?
    }
    private struct Trouble: Error { var text: String; var forGood: Bool; var said: String? }

    @Published var open = false
    @Published private(set) var keys: Keys?
    @Published private(set) var sent: [Sent] = []
    @Published private(set) var busy = false
    @Published var problem: String?

    private let queue = Outbox(key: "strava")
    private let api = "https://www.strava.com/api/v3"
    /// The domain that the person writes in Strava as "Authorization Callback Domain".
    static let domain = "teepapp.com"
    private var sending = false
    private var web: ASWebAuthenticationSession?

    override init() {
        super.init()
        #if DEBUG
        let screen = ProcessInfo.processInfo.environment["TEEP_LIVE"] ?? ""
        if screen.hasPrefix("strava") {
            if screen == "stravaon" {
                keys = Keys(id: "0", secret: "", refresh: "x")
                sent = [.init(id: "1", title: "פלג גוף עליון", day: "2026-01-04", state: .done, note: StravaFile.Way.bare.note, said: "201: Upload file invalid | There was an error processing your activity."),
                        .init(id: "2", title: "רגליים", day: "2026-01-02", state: .failed, note: "סטרווה לא קיבלה את האימון", said: "400: Bad Request | Upload file invalid", refused: true),
                        .init(id: "3", title: "רגליים", day: "2026-01-01", state: .failed, note: "סטרווה לא קיבלה את האימון")]
                sample = ["2"]
            }
            return
        }
        #endif
        keys = Keychain.read().flatMap { try? JSONDecoder().decode(Keys.self, from: $0) }
        sent = UserDefaults.standard.data(forKey: "stravaSent").flatMap { try? JSONDecoder().decode([Sent].self, from: $0) } ?? []
    }

    var on: Bool { keys?.ready == true }
    private var sample: Set<String>?
    /// Workouts that are still on this iPhone, so they can be sent.
    var held: Set<String> { sample ?? Set(queue.all.compactMap { (try? JSONDecoder().decode(WorkoutResult.self, from: $0))?.id }) }

    private func keep(_ k: Keys?) {
        keys = k
        if let k, let d = try? JSONEncoder().encode(k) { Keychain.write(d) } else { Keychain.remove() }
    }

    // MARK: the connection

    func connect(id: String, secret: String) {
        let id = id.trimmingCharacters(in: .whitespacesAndNewlines), secret = secret.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty, id.allSatisfy(\.isNumber), secret.count >= 20, !busy else { problem = "המספר (Client ID) הוא רק ספרות, והסוד (Client Secret) הוא שורה ארוכה. להעתיק שוב את שניהם."; return }
        busy = true
        problem = nil
        let state = UUID().uuidString, back = "teep://\(Strava.domain)/strava"
        var u = URLComponents(string: "https://www.strava.com/oauth/mobile/authorize")!
        u.queryItems = [.init(name: "client_id", value: id), .init(name: "redirect_uri", value: back), .init(name: "response_type", value: "code"),
                        .init(name: "approval_prompt", value: "auto"), .init(name: "scope", value: "activity:write"), .init(name: "state", value: state)]
        let w = ASWebAuthenticationSession(url: u.url!, callbackURLScheme: "teep") { url, error in
            Task { @MainActor in
                defer { self.busy = false; self.web = nil }
                guard let url else {
                    if (error as? ASWebAuthenticationSessionError)?.code != .canceledLogin { self.problem = "סטרווה לא נפתחה. לנסות שוב." }
                    return
                }
                let q = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
                func one(_ n: String) -> String? { q.first { $0.name == n }?.value }
                guard one("state") == state, let code = one("code") else { self.problem = "החיבור לא אושר בסטרווה."; return }
                guard (one("scope") ?? "").contains("activity:write") else { self.problem = "בסטרווה צריך להשאיר מסומן את האישור להעלות פעילויות."; return }
                do {
                    try await self.token(Keys(id: id, secret: secret), ["code": code, "grant_type": "authorization_code"])
                    self.flush()
                } catch { self.problem = (error as? Trouble)?.text ?? "אין חיבור לרשת" }
            }
        }
        w.presentationContextProvider = self
        web = w
        if !w.start() { busy = false; problem = "סטרווה לא נפתחה. לנסות שוב." }
    }

    /// Forgets everything here, and tells Strava that the permission is over.
    func disconnect() {
        let old = keys
        keep(nil)
        for d in queue.all { queue.remove(d) }
        sent = []
        keepSent()
        guard let old, old.ready else { return }
        Task {
            var r = URLRequest(url: URL(string: "https://www.strava.com/oauth/revoke")!)
            r.httpMethod = "POST"
            r.setValue("Basic " + Data("\(old.id):\(old.secret)".utf8).base64EncodedString(), forHTTPHeaderField: "Authorization")
            r.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            r.httpBody = Strava.form(["token": old.refresh])
            _ = try? await URLSession.shared.data(for: r)
        }
    }

    private static func form(_ f: [String: String]) -> Data {
        let fine = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
        return Data(f.map { "\($0)=\($1.addingPercentEncoding(withAllowedCharacters: fine) ?? "")" }.joined(separator: "&").utf8)
    }

    private struct Token: Decodable { var access_token: String; var refresh_token: String; var expires_at: Double }

    private func token(_ k: Keys, _ more: [String: String]) async throws {
        var r = URLRequest(url: URL(string: api + "/oauth/token")!)
        r.httpMethod = "POST"
        r.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        r.httpBody = Strava.form(more.merging(["client_id": k.id, "client_secret": k.secret]) { a, _ in a })
        let (d, code) = try await load(r)
        guard code == 200, let t = try? JSONDecoder().decode(Token.self, from: d) else {
            if (400..<500).contains(code), code != 429 { throw Trouble(text: "סטרווה לא קיבלה את המפתחות. לבדוק אותם ולהתחבר שוב.", forGood: false) }
            throw Trouble(text: "סטרווה לא עונה כרגע", forGood: false)
        }
        var n = k
        n.access = t.access_token
        n.refresh = t.refresh_token
        n.expires = t.expires_at
        keep(n)
    }

    private func load(_ r: URLRequest) async throws -> (Data, Int) {
        do {
            let (d, a) = try await URLSession.shared.data(for: r)
            return (d, (a as? HTTPURLResponse)?.statusCode ?? 0)
        } catch { throw Trouble(text: "אין חיבור לרשת", forGood: false) }
    }

    /// A key lasts six hours, and then it is changed for a new one.
    private func access() async throws -> String {
        guard let k = keys, k.ready else { throw Trouble(text: "סטרווה לא מחוברת", forGood: false) }
        if k.expires < Date().timeIntervalSince1970 + 300 { try await token(k, ["grant_type": "refresh_token", "refresh_token": k.refresh]) }
        return keys?.access ?? ""
    }

    // MARK: workouts

    /// Every workout of the watch from the moment that Strava is connected. Earlier ones are not sent.
    func take(_ r: WorkoutResult) {
        guard on, r.detail != nil, !sent.contains(where: { $0.id == r.id }), let d = try? JSONEncoder().encode(r) else { return }
        sent.insert(.init(id: r.id, title: StravaFile.title(r), day: r.day, state: .waiting), at: 0)
        queue.add(d)
        let held = self.held
        sent = sent.enumerated().filter { $0.offset < 30 || held.contains($0.element.id) }.map(\.element)
        keepSent()
        flush()
    }

    private func keepSent() { UserDefaults.standard.set(try? JSONEncoder().encode(sent), forKey: "stravaSent") }
    private func mark(_ id: String, _ s: Sent.State, _ t: Trouble? = nil) {
        guard let i = sent.firstIndex(where: { $0.id == id }) else { return }
        sent[i].state = s
        sent[i].note = t?.text
        sent[i].said = t?.said
        // while it is on its way again it is still one that was refused, also if the app is closed in the middle
        if s != .working { sent[i].refused = t?.forGood == true ? true : nil }
        keepSent()
    }

    /// asked = the person pressed the button, so workouts that Strava refused go too.
    func flush(asked: Bool = false) {
        guard on, !sending, !queue.all.isEmpty else { return }
        sending = true
        var task = UIBackgroundTaskIdentifier.invalid
        task = UIApplication.shared.beginBackgroundTask { UIApplication.shared.endBackgroundTask(task); task = .invalid }
        Task {
            defer {
                sending = false
                if task != .invalid { UIApplication.shared.endBackgroundTask(task) }
            }
            for d in queue.all {
                guard let r = try? JSONDecoder().decode(WorkoutResult.self, from: d) else { queue.remove(d); continue }
                guard StravaFile.goes(refused: sent.first { $0.id == r.id }?.refused == true, asked: asked) else { continue }
                mark(r.id, .working)
                do {
                    let key = try await access()
                    var went: Trouble?
                    if r.run != nil { try await run(r, key) } else { went = try await sets(r, key) }
                    queue.remove(d)
                    mark(r.id, .done, went)
                } catch {
                    let t = error as? Trouble ?? Trouble(text: "השליחה נכשלה", forGood: false)
                    mark(r.id, .failed, t)
                    // a workout that Strava refused stays here and does not stop the others. With any other trouble the rest waits for the next time
                    if !t.forGood { return }
                }
            }
        }
    }

    private struct Upload: Decodable { var id_str: String?; var status: String?; var error: String?; var activity_id: Int? }

    /// Tries the whole file, then a simpler one, then an activity that is typed in. Goes on only when Strava said a clear no.
    /// Returns what the person is told when it went in a simpler way, with Strava's own words about the ways it refused.
    private func sets(_ r: WorkoutResult, _ key: String) async throws -> Trouble? {
        var no: [String] = []
        for way in StravaFile.Way.allCases {
            // with no pulse the second file is the same as the third
            if way == .pulse, StravaFile.make(r, way: .pulse)?.streams == nil { continue }
            do {
                if way == .typed { try await typed(r, key) } else { try await upload(r, key, way) }
                return way.note.map { Trouble(text: $0, forGood: false, said: StravaFile.join(no)) }
            } catch let t as Trouble where t.forGood {
                if let s = t.said { no.append(s) }
                if way == .typed { throw Trouble(text: t.text, forGood: true, said: StravaFile.join(no)) }
            }
        }
        return nil
    }

    private func upload(_ r: WorkoutResult, _ key: String, _ way: StravaFile.Way) async throws {
        let e = JSONEncoder()
        // each file has a name of its own, and the same one every time, so Strava can tell a workout that it already has
        let name = "teep-\(r.id)" + way.mark
        guard let f = StravaFile.make(r, way: way), let file = try? e.encode(f) else { throw Trouble(text: "אין מה לשלוח", forGood: true) }
        let line = "teep-\(UUID().uuidString)"
        var body = Data()
        for (n, v) in [("data_type", "json"), ("sport_type", "WeightTraining"), ("name", StravaFile.title(r)), ("description", StravaFile.words(r)), ("trainer", "0"), ("external_id", name)] {
            body += Data("--\(line)\r\nContent-Disposition: form-data; name=\"\(n)\"\r\n\r\n\(v)\r\n".utf8)
        }
        body += Data("--\(line)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"\(name).json\"\r\nContent-Type: application/json\r\n\r\n".utf8) + file + Data("\r\n--\(line)--\r\n".utf8)
        var q = URLRequest(url: URL(string: api + "/uploads")!)
        q.httpMethod = "POST"
        q.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        q.setValue("multipart/form-data; boundary=\(line)", forHTTPHeaderField: "Content-Type")
        q.httpBody = body
        let (d, code) = try await load(q)
        var u = try answer(d, code), raw = d
        // Strava works on the file for a few seconds. A workout it already has counts as sent
        for _ in 0..<8 {
            if let bad = u.error, !bad.isEmpty {
                if bad.lowercased().contains("duplicate") { return }
                throw Trouble(text: "סטרווה לא קיבלה את האימון", forGood: true, said: said(raw, code))
            }
            guard u.activity_id == nil, let id = u.id_str, id.allSatisfy(\.isNumber) else { return }
            try? await Task.sleep(for: .seconds(2))
            var again = URLRequest(url: URL(string: api + "/uploads/" + id)!)
            again.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
            // it is there already, so trouble on the way back does not send it twice
            guard let (d, code) = try? await load(again), code == 200, let n = try? JSONDecoder().decode(Upload.self, from: d) else { return }
            u = n
            raw = d
        }
    }

    private func answer(_ d: Data, _ code: Int) throws -> Upload {
        let u = try? JSONDecoder().decode(Upload.self, from: d)
        if (200..<300).contains(code) { return u ?? Upload() }
        if code == 409 || u?.error?.lowercased().contains("duplicate") == true { return Upload() }
        let why = said(d, code)
        switch code {
        case 401, 403: throw Trouble(text: "אין לסטרווה אישור. להתנתק ולהתחבר שוב", forGood: false, said: why)
        case 429: throw Trouble(text: "יותר מדי שליחות. ננסה שוב אחר כך", forGood: false, said: why)
        case 400..<500: throw Trouble(text: "סטרווה לא קיבלה את האימון", forGood: true, said: why)
        default: throw Trouble(text: "סטרווה לא עונה כרגע", forGood: false, said: why)
        }
    }

    private func said(_ d: Data, _ code: Int) -> String {
        StravaFile.said(d, code, hide: [keys?.access, keys?.refresh, keys?.secret].compactMap { $0 })
    }

    /// A run of the watch app has no map, so it goes as an activity that was typed in.
    private func run(_ r: WorkoutResult, _ key: String) async throws {
        guard let x = r.run, let at = r.detail?.start else { throw Trouble(text: "אין מה לשלוח", forGood: true) }
        try await create(r, key, at: at, ["sport_type": "Run", "elapsed_time": String(Int(x.t.rounded())), "distance": String(Int(x.m.rounded()))])
    }

    private func typed(_ r: WorkoutResult, _ key: String) async throws {
        guard let d = r.detail, d.secs > 0 else { throw Trouble(text: "אין מה לשלוח", forGood: true) }
        try await create(r, key, at: d.start, ["sport_type": "WeightTraining", "elapsed_time": String(d.secs)])
    }

    private func create(_ r: WorkoutResult, _ key: String, at: Double, _ more: [String: String]) async throws {
        var q = URLRequest(url: URL(string: api + "/activities")!)
        q.httpMethod = "POST"
        q.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        q.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        q.httpBody = Strava.form(more.merging(["name": StravaFile.title(r), "description": StravaFile.words(r),
                                               "start_date_local": StravaFile.local(Date(timeIntervalSince1970: at), .current, "yyyy-MM-dd'T'HH:mm:ss")]) { a, _ in a })
        let (d, code) = try await load(q)
        _ = try answer(d, code)
    }
}

extension Strava: ASWebAuthenticationPresentationContextProviding {
    nonisolated func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        MainActor.assumeIsolated {
            UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first ?? ASPresentationAnchor()
        }
    }
}

/// One entry, only on this iPhone: it is not in a backup that moves to another one, and not in iCloud.
private enum Keychain {
    private static var find: [CFString: Any] { [kSecClass: kSecClassGenericPassword, kSecAttrService: "com.teepapp.teep.strava", kSecAttrAccount: "keys"] }
    static func read() -> Data? {
        var out: CFTypeRef?
        let q = find.merging([kSecReturnData: true, kSecMatchLimit: kSecMatchLimitOne]) { a, _ in a }
        return SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess ? out as? Data : nil
    }
    static func write(_ d: Data) {
        remove()
        // a workout may arrive while the iPhone is locked
        SecItemAdd(find.merging([kSecValueData: d, kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]) { a, _ in a } as CFDictionary, nil)
    }
    static func remove() { SecItemDelete(find as CFDictionary) }
}

struct StravaView: View {
    @EnvironmentObject var strava: Strava
    @Environment(\.dismiss) private var dismiss
    @State private var id = ""
    @State private var secret = ""
    @State private var sure = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Text("סטרווה").font(.largeTitle.weight(.heavy))
                    Spacer()
                    Button { dismiss() } label: { Image(systemName: "xmark").font(.headline).frame(width: 44, height: 44).contentShape(Rectangle()) }.accessibilityLabel("לסגור")
                }
                if strava.on { connected } else { setup }
                if let p = strava.problem { Text(p).font(.headline).padding(12).frame(maxWidth: .infinity, alignment: .leading).overlay(Rectangle().strokeBorder(LockCard.lime, lineWidth: 2)) }
            }
            .padding(20)
        }
        .foregroundStyle(LockCard.paper).tint(LockCard.lime)
        .background(LockCard.ink.ignoresSafeArea())
        .environment(\.layoutDirection, .rightToLeft)
    }

    @ViewBuilder private var setup: some View {
        Text("כל אימון שתסיים בשעון יעלה לבד לסטרווה שלך: התרגילים, הסטים, הזמן והדופק. נשלח ישר מהאייפון, ו־TEEP לא קוראת שום דבר מסטרווה.").foregroundStyle(LockCard.dim)
        VStack(alignment: .leading, spacing: 12) {
            step(1, "פותחים את דף המפתחות של סטרווה ונכנסים לחשבון שלך.")
            Link(destination: URL(string: "https://www.strava.com/settings/api")!) { wide("לפתוח את הדף בסטרווה") }
            step(2, "ממלאים שם (למשל My TEEP), קטגוריה, ואתר: https://teepapp.com")
            step(3, "בשדה Authorization Callback Domain כותבים בדיוק: \(Strava.domain)")
            step(4, "מעתיקים לכאן את Client ID ואת Client Secret. הם נשמרים רק באייפון הזה.")
        }
        field("Client ID", TextField("", text: $id).keyboardType(.numberPad))
        field("Client Secret", SecureField("", text: $secret).textContentType(.none))
        Button { strava.connect(id: id, secret: secret) } label: {
            Text(strava.busy ? "מתחברים…" : "להתחבר לסטרווה").font(.title3.weight(.heavy)).foregroundStyle(LockCard.ink).frame(maxWidth: .infinity, minHeight: 60).background(LockCard.lime).contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(strava.busy || id.isEmpty || secret.isEmpty).opacity(id.isEmpty || secret.isEmpty ? 0.55 : 1)
    }

    @ViewBuilder private var connected: some View {
        let held = strava.held
        Label("מחובר. כל אימון מהשעון יעלה לבד", systemImage: "checkmark").font(.headline)
        if strava.sent.isEmpty { Text("עוד לא נשלח אימון. הבא שתסיים בשעון יופיע כאן.").foregroundStyle(LockCard.dim) }
        ForEach(strava.sent) { s in
            VStack(alignment: .leading, spacing: 2) {
                Text(s.title).font(.headline)
                Text(line(s)).foregroundStyle(LockCard.dim)
                if s.state == .failed || s.state == .done, let t = s.said {
                    Text(s.state == .done ? "מה סטרווה ענתה על הקובץ המלא:" : "התשובה של סטרווה:").font(.subheadline).foregroundStyle(LockCard.dim).padding(.top, 6)
                    Text(t).font(.subheadline.monospaced()).textSelection(.enabled).multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading).environment(\.layoutDirection, .leftToRight)
                }
                if s.state == .failed, !held.contains(s.id) {
                    Text("האימון הזה כבר לא שמור באייפון, ולכן אי אפשר לשלוח אותו שוב.").font(.subheadline).foregroundStyle(LockCard.dim).padding(.top, 6)
                }
            }
            .padding(12).frame(maxWidth: .infinity, alignment: .leading).overlay(Rectangle().strokeBorder(LockCard.dim.opacity(0.5), lineWidth: 1))
        }
        if strava.sent.contains(where: { ($0.state == .failed || $0.state == .waiting) && held.contains($0.id) }) { Button { strava.flush(asked: true) } label: { wide("לנסות לשלוח שוב") }.buttonStyle(.plain) }
        Button { if sure { strava.disconnect(); sure = false } else { sure = true } } label: { wide(sure ? "ללחוץ שוב כדי להתנתק" : "להתנתק מסטרווה") }.buttonStyle(.plain)
    }

    private func line(_ s: Strava.Sent) -> String {
        let p = s.day.split(separator: "-").compactMap { Int($0) }, day = p.count == 3 ? "\(p[2]).\(p[1])" : s.day
        switch s.state {
        case .done: return "\(day) · נשלח ✓" + (s.note.map { ", \($0)" } ?? "")
        case .waiting: return "\(day) · מחכה לשליחה"
        case .working: return "\(day) · נשלח עכשיו"
        case .failed: return "\(day) · לא נשלח" + (s.note.map { ": \($0)" } ?? "")
        }
    }

    private func step(_ n: Int, _ t: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) { Text("\(n)").font(.headline).foregroundStyle(LockCard.lime); Text(t).textSelection(.enabled) }
    }
    private func wide(_ t: String) -> some View {
        Text(t).font(.headline).frame(maxWidth: .infinity, minHeight: 52).overlay(Rectangle().strokeBorder(LockCard.dim, lineWidth: 1)).contentShape(Rectangle())
    }
    private func field(_ name: String, _ f: some View) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(name).font(.subheadline).foregroundStyle(LockCard.dim)
            f.textInputAutocapitalization(.never).autocorrectionDisabled().environment(\.layoutDirection, .leftToRight)
                .padding(12).frame(minHeight: 50).overlay(Rectangle().strokeBorder(LockCard.dim, lineWidth: 1)).accessibilityLabel(name)
        }
    }
}
