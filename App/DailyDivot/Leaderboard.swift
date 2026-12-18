import Foundation
import Security
import DivotCore

/// Talks to the Daily Divot leaderboard server (server/ in this repo).
///
/// Only today's official course counts, and only the first time through it: each finished hole is
/// queued with its shots and posted in order. The server replays the shots and keeps the score the
/// replay gives. Posting survives being offline: the queue is saved and retried.
@MainActor @Observable
final class Leaderboard {
    static let shared = Leaderboard()

    /// The live Worker (server/ in this repo, on Blake's Cloudflare account). Nil would turn the leaderboard off.
    /// For testing, launch with `-leaderboard http://localhost:8787` to use a local `npm run dev` server instead.
    static let server: URL? = servers.first

    /// Same Worker on two addresses. Dimple's own domain comes first; the old workers.dev address is the
    /// backup, because some Wi-Fi filters, VPNs and ad blockers refuse workers.dev (error -1200).
    /// If a phone can't connect to one, it switches to the other and remembers which one worked.
    static let servers: [URL] = {
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "-leaderboard"), i + 1 < args.count { return [URL(string: args[i + 1])].compactMap { $0 } }
        return ["https://dailydimple.com", "https://daily-divot.blakesimkins.workers.dev"].compactMap { URL(string: $0) }
    }()
    /// Index into `servers` of the address that last worked on this phone.
    @ObservationIgnored private var serverIndex = UserDefaults.standard.integer(forKey: "dd.lb.server")
    /// Connection errors where the request never reached the server, so trying the other address is safe.
    private static let switchCodes: Set<Int> = [
        NSURLErrorSecureConnectionFailed, NSURLErrorServerCertificateHasBadDate, NSURLErrorServerCertificateUntrusted,
        NSURLErrorServerCertificateHasUnknownRoot, NSURLErrorServerCertificateNotYetValid,
        NSURLErrorClientCertificateRejected, NSURLErrorClientCertificateRequired,
        NSURLErrorCannotFindHost, NSURLErrorCannotConnectToHost, NSURLErrorDNSLookupFailed, NSURLErrorAppTransportSecurityRequiresSecureConnection,
    ]
    static let testServer = ProcessInfo.processInfo.arguments.contains("-leaderboard")

    /// This app's build number (TestFlight builds are dated, e.g. 202612172139; Xcode runs are "1").
    /// Sent with every request as X-Dimple-Build, so the server can ask old builds to update.
    static let appBuild: Int = Int(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "") ?? 0
    /// Oldest build the server still takes scores from (GET /v1/app), remembered between launches.
    private(set) var minBuild = UserDefaults.standard.integer(forKey: "dd.minBuild")
    /// True when this build is too old to play today's course or challenges: the app shows "Update Dimple".
    /// Builds run from Xcode (small build numbers) are never too old.
    var needsUpdate: Bool { Leaderboard.appBuild >= 1_000_000_000 && Leaderboard.appBuild < minBuild }

    struct Player: Codable, Equatable { var id: String; var name: String; var code: String
        /// The golfer face the server has for me (nil until sent; older saves don't have it).
        var golfer: String? }
    struct Friend: Codable, Identifiable, Hashable { var id: String; var name: String; var golfer: String? }
    struct Standing: Codable, Equatable {
        struct Ahead: Codable, Equatable { var name: String; var by: Int }
        var rank: Int
        var of: Int
        var ahead: Ahead?
    }
    struct Row: Codable, Identifiable, Equatable {
        var id: String
        var name: String
        var golfer: String?
        var thru: Int
        var strokes: Int
        var toPar: Int
        var done: Bool
        var me: Bool
        var friend: Bool
        var rank: Int
    }
    struct Board: Codable, Equatable {
        var date: String
        var scope: String
        var par: Int
        var total: Int
        var standing: Standing?
        var rows: [Row]
    }

    private(set) var player: Player?
    private(set) var friends: [Friend] = []
    /// Today's friends standing, for the line on the hole card.
    private(set) var standing: Standing?
    private(set) var lastError: String?

    var enabled: Bool { Leaderboard.server != nil }
    /// Invite links use Dimple's own web address (the same Worker as `server`, on dailydimple.com).
    /// A test server from `-leaderboard` keeps its own address.
    static let webSite: URL? = testServer ? server : URL(string: "https://dailydimple.com")
    var inviteURL: URL? { player.flatMap { p in Leaderboard.webSite?.appendingPathComponent("f/\(p.code)") } }

    // Finished holes waiting to be posted.
    private struct Pending: Codable { var date: String; var hole: Int; var strokes: Int; var shots: [[Double]] }
    @ObservationIgnored private var queue: [Pending] = []
    /// Per day: holes already accepted (or queued). A replayed day course is practice.
    @ObservationIgnored private var counted: [String: Int] = [:]
    @ObservationIgnored private var flushing = false
    @ObservationIgnored private let defaults = UserDefaults.standard

    private init() {
        player = load("dd.lb.player")
        friends = load("dd.lb.friends") ?? []
        queue = load("dd.lb.queue") ?? []
        counted = load("dd.lb.counted") ?? [:]
        if player != nil, Keychain.token == nil { player = nil }   // no secret any more: start fresh
        // The secret outlives deleting the app (it's in the Keychain), so after a reinstall the
        // player gets their own name, code and friends back instead of a new account.
        if player == nil, Keychain.token != nil { Task { await restorePlayer() } }
        if player != nil { Task { await syncGolfer() } }
        if Leaderboard.testServer { Task { await testSetup() } }
        Task { await checkBuild() }
    }

    /// Asks the server which builds may still post scores. Called at launch and whenever the app comes back.
    func checkBuild() async {
        struct App: Decodable { var minBuild: Int }
        guard let a: App = await call("GET", "v1/app", auth: false) else { return }
        setMinBuild(a.minBuild)
    }

    /// The server refused a score because this build is too old (426).
    func markTooOld() { setMinBuild(max(minBuild, Leaderboard.appBuild + 1)) }

    private func setMinBuild(_ n: Int) {
        guard n != minBuild else { return }
        minBuild = n
        defaults.set(n, forKey: "dd.minBuild")
    }

    /// True while a reinstalled phone is getting its account back from the Keychain secret.
    /// Don't make a new player meanwhile: that would replace the secret and lose the old account.
    private(set) var restoring = false

    private func restorePlayer() async {
        struct Me: Decodable { var id: String; var name: String; var code: String; var golfer: String?; var friends: [Friend] }
        restoring = true
        defer { restoring = false }
        guard let me: Me = await call("GET", "v1/me") else {
            if lastError?.hasPrefix("unknown token") == true { Keychain.token = nil }
            return
        }
        player = Player(id: me.id, name: me.name, code: me.code, golfer: me.golfer)
        friends = me.friends
        save()
        // A reinstall lost the golfer picked on this phone: take the server's back instead of sending Rook.
        if UserDefaults.standard.string(forKey: Golfer.defaultsKey) == nil, let g = me.golfer {
            UserDefaults.standard.set(g, forKey: Golfer.defaultsKey)
        }
        await syncGolfer()
        await refreshStanding(date: CourseDate.today())
    }

    /// Test builds only: `-lbname Tester -lbfriends CODE1,CODE2` joins and adds friends without typing.
    private func testSetup() async {
        let args = ProcessInfo.processInfo.arguments
        func arg(_ k: String) -> String? { args.firstIndex(of: k).flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil } }
        if player == nil, let name = arg("-lbname") { _ = await createPlayer(name: name) }
        for code in (arg("-lbfriends") ?? "").split(separator: ",") { _ = await addFriend(code: String(code)) }
        print("Leaderboard test player:", player?.name ?? "none", player?.code ?? "")
    }

    // MARK: game hooks

    /// Is this hole of today's course the player's first time through it (so it counts)?
    func counts(date: String, hole: Int) -> Bool { enabled && (counted[date] ?? 0) == hole }

    /// Call when a hole of today's course ends. `hole` is 0-based; `shots` is every [club, power, yaw] hit on it, plus [dir, step] when spin was swiped mid-air.
    func holeFinished(date: String, hole: Int, strokes: Int, shots: [[Double]]) {
        guard counts(date: date, hole: hole), !shots.isEmpty else { return }
        counted[date] = hole + 1
        counted = counted.filter { $0.key >= CourseDate.today(Date().addingTimeInterval(-3 * 86400)) }
        queue.append(Pending(date: date, hole: hole + 1, strokes: strokes, shots: shots))
        save()
        Task { await flush(); await refreshStanding(date: date) }
    }

    // MARK: player and friends

    func createPlayer(name: String) async -> Bool {
        struct Created: Decodable { var id: String; var token: String; var name: String; var code: String }
        guard let c: Created = await call("POST", "v1/players", body: ["name": name], auth: false) else { return false }
        Keychain.token = c.token
        player = Player(id: c.id, name: c.name, code: c.code)
        save()
        await syncGolfer()
        await flush()
        await refreshStanding(date: CourseDate.today())
        return true
    }

    /// Changes your nickname everywhere on the leaderboard. Returns false on failure (see `lastError`).
    @discardableResult
    func rename(_ name: String) async -> Bool {
        struct Me: Decodable { var id: String; var name: String; var code: String; var golfer: String?; var friends: [Friend] }
        guard let me: Me = await call("PATCH", "v1/me", body: ["name": name]) else { return false }
        apply(me.name, me.code, me.friends)
        return true
    }

    /// Sends the golfer picked on this phone if the server has a different one. Looks only.
    func syncGolfer() async {
        struct Me: Decodable { var golfer: String? }
        let mine = Golfer.saved
        guard player != nil, player?.golfer != mine else { return }
        if let me: Me = await call("PATCH", "v1/me", body: ["golfer": mine]) {
            player?.golfer = me.golfer
            save()
        }
    }

    func refreshFriends() async {
        struct Me: Decodable { var id: String; var name: String; var code: String; var golfer: String?; var friends: [Friend] }
        if let me: Me = await call("GET", "v1/me") { apply(me.name, me.code, me.friends) }
    }

    private func apply(_ name: String, _ code: String, _ list: [Friend]) {
        player?.name = name
        player?.code = code
        friends = list
        save()
    }

    /// Adds a friend by their 6-letter code. Returns their name, or nil (see `lastError`).
    func addFriend(code: String) async -> String? {
        struct Added: Decodable { var friend: Friend }
        guard let a: Added = await call("POST", "v1/friends", body: ["code": code]) else { return nil }
        if !friends.contains(a.friend) { friends.append(a.friend); friends.sort { $0.name < $1.name } }
        save()
        await refreshStanding(date: CourseDate.today())
        return a.friend.name
    }

    /// Adds a friend picked from search or the Everyone board.
    func addFriend(id: String) async -> String? {
        struct Added: Decodable { var friend: Friend }
        guard let a: Added = await call("POST", "v1/friends", body: ["id": id]) else { return nil }
        if !friends.contains(a.friend) { friends.append(a.friend); friends.sort { $0.name < $1.name } }
        save()
        await refreshStanding(date: CourseDate.today())
        return a.friend.name
    }

    struct Found: Decodable, Identifiable, Equatable { var id: String; var name: String; var friend: Bool }

    /// Players whose nickname contains `q` (or whose friend code is `q`).
    func search(_ q: String) async -> [Found] {
        struct Res: Decodable { var players: [Found] }
        let enc = q.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
        return (await call("GET", "v1/players?q=\(enc)") as Res?)?.players ?? []
    }

    func removeFriend(_ f: Friend) async {
        struct OK: Decodable { var ok: Bool }
        let _: OK? = await call("DELETE", "v1/friends/\(f.id)")
        friends.removeAll { $0.id == f.id }
        save()
        await refreshStanding(date: CourseDate.today())
    }

    /// Handles dailydivot://friend/CODE links from the invite page.
    func handle(url: URL) {
        guard url.scheme == "dailydivot", url.host == "friend", let code = url.pathComponents.last, code.count >= 6 else { return }
        if player == nil { pendingFriendCode = code; return }
        Task { _ = await addFriend(code: code) }
    }
    /// A friend code from an invite link that arrived before the player picked a nickname.
    var pendingFriendCode: String?

    // MARK: boards

    func board(date: String, everyone: Bool) async -> Board? {
        await call("GET", "v1/leaderboard/\(date)?scope=\(everyone ? "all" : "friends")")
    }

    func refreshStanding(date: String) async {
        guard player != nil else { return }
        if let b = await board(date: date, everyone: false) { standing = b.standing }
    }

    // MARK: posting

    /// Why a hole's score was refused, shown on the board (nil when all is well).
    private(set) var postProblem: String?

    func flush() async {
        guard player != nil, !flushing else { return }
        flushing = true
        defer { flushing = false }
        struct Posted: Decodable { var hole: Int; var strokes: Int }
        while let p = queue.first {
            let body: [String: Any] = ["shots": p.shots, "strokes": p.strokes]
            let (status, _): (Int, Posted?) = await send("PUT", "v1/rounds/\(p.date)/\(p.hole)", body: body)
            if status == 0 || status >= 500 { return }        // offline or server trouble: try later
            // This build is too old to post: keep the hole for after the update, and show "Update Dimple".
            if status == 426 { markTooOld(); return }
            if !(200..<300).contains(status) {
                // Refused for good: say so on the board instead of dropping it silently.
                postProblem = "Hole \(p.hole) didn't count: \(lastError ?? "refused (\(status))")"
            }
            queue.removeFirst()                                 // accepted, or refused for good (logged)
            save()
        }
    }

    // MARK: plumbing

    /// Also used by Challenges, which shares this player and server.
    func call<T: Decodable>(_ method: String, _ path: String, body: [String: Any]? = nil, auth: Bool = true) async -> T? {
        let (status, value): (Int, T?) = await send(method, path, body: body, auth: auth)
        return (200..<300).contains(status) ? value : nil
    }

    private struct Err: Decodable { var error: String }

    func send<T: Decodable>(_ method: String, _ path: String, body: [String: Any]? = nil, auth: Bool = true) async -> (Int, T?) {
        let servers = Leaderboard.servers
        guard !servers.isEmpty else { return (0, nil) }
        let first = min(max(serverIndex, 0), servers.count - 1)
        var result: (Int, T?) = (0, nil)
        for step in 0..<servers.count {
            let i = (first + step) % servers.count
            let (r, connectFailed): ((Int, T?), Bool) = await send(to: servers[i], method, path, body: body, auth: auth)
            result = r
            if !connectFailed {
                if i != serverIndex { serverIndex = i; defaults.set(i, forKey: "dd.lb.server") }
                break
            }
        }
        return result
    }

    /// One try at one address. `connectFailed` means the request never got there (blocked, bad certificate, no such host).
    private func send<T: Decodable>(to base: URL, _ method: String, _ path: String, body: [String: Any]?, auth: Bool) async -> ((Int, T?), Bool) {
        guard let url = URL(string: path, relativeTo: base) else { return ((0, nil), false) }
        var req = URLRequest(url: url, timeoutInterval: 15)
        req.httpMethod = method
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(String(Leaderboard.appBuild), forHTTPHeaderField: "X-Dimple-Build")
        if auth {
            guard let t = Keychain.token else { return ((0, nil), false) }
            req.setValue("Bearer \(t)", forHTTPHeaderField: "Authorization")
        }
        if let body { req.httpBody = try? JSONSerialization.data(withJSONObject: body) }
        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if !(200..<300).contains(status) {
                lastError = (try? JSONDecoder().decode(Err.self, from: data))?.error ?? "Something went wrong (\(status))"
                print("Leaderboard \(method) \(path): \(status) \(lastError ?? "")")
                return ((status, nil), false)
            }
            lastError = nil
            return ((status, try? JSONDecoder().decode(T.self, from: data)), false)
        } catch {
            // The screen closed or refreshed mid-request: that's not a problem worth showing.
            if error is CancellationError || (error as NSError).code == NSURLErrorCancelled { return ((0, nil), false) }
            // Keep the system's error code visible, so a screenshot tells us why (e.g. -1009 offline, -1003 host not found).
            let code = (error as NSError).code
            lastError = Leaderboard.switchCodes.contains(code) && code != NSURLErrorCannotFindHost && code != NSURLErrorDNSLookupFailed
                ? "This Wi-Fi seems to block the leaderboard. Try cellular or another network (\(code))."
                : "Can't reach the leaderboard right now (\(code))."
            print("Leaderboard \(method) \(base.host ?? "") \(path): \(error)")
            return ((0, nil), Leaderboard.switchCodes.contains(code))
        }
    }

    private func load<T: Decodable>(_ key: String) -> T? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }

    private func save() {
        let e = JSONEncoder()
        defaults.set(try? e.encode(player), forKey: "dd.lb.player")
        defaults.set(try? e.encode(friends), forKey: "dd.lb.friends")
        defaults.set(try? e.encode(queue), forKey: "dd.lb.queue")
        defaults.set(try? e.encode(counted), forKey: "dd.lb.counted")
    }
}

/// The player's secret token lives in the Keychain, not in UserDefaults.
enum Keychain {
    private static let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                               kSecAttrService as String: "com.blakesimkins.dailydivot.leaderboard",
                                               kSecAttrAccount as String: "token"]
    static var token: String? {
        get {
            var q = query
            q[kSecReturnData as String] = true
            var out: CFTypeRef?
            guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
            return String(data: d, encoding: .utf8)
        }
        set {
            SecItemDelete(query as CFDictionary)
            guard let v = newValue else { return }
            var q = query
            q[kSecValueData as String] = Data(v.utf8)
            q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            SecItemAdd(q as CFDictionary, nil)
        }
    }
}
