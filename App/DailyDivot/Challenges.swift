import SwiftUI
import DivotCore

/// A friend challenge: two players (or a group of up to 7), one world, the same 9 holes, 24 hours to play them.
/// Holes are checked on the server by replaying their shots, just like the daily leaderboard.
struct Challenge: Codable, Identifiable, Equatable {
    struct Side: Codable, Equatable {
        var thru: Int
        var strokes: Int
        var toPar: Int
        var cards: [Int?]
    }
    struct Who: Codable, Equatable { var id: String; var name: String }
    /// Everyone in the challenge (servers before group challenges don't send this).
    struct Player: Codable, Equatable, Identifiable {
        var id: String
        var name: String
        var host: Bool
        var declined: Bool
        var thru: Int
        var strokes: Int
        var toPar: Int
        var cards: [Int?]
        /// 1 for the winner(s), once it's over. Nil while open, or for anyone who didn't finish.
        var place: Int?
        var me: Bool
        var side: Side { Side(thru: thru, strokes: strokes, toPar: toPar, cards: cards) }
    }

    var id: String
    var world: String
    var date: String
    var created: Double
    var expires: Double
    /// I sent it (otherwise a friend challenged me).
    var mine: Bool
    var them: Who
    var me: Side
    /// The other player (in a group: whoever is doing best).
    var other: Side
    var players: [Player]?
    var par: Int
    var pars: [Int]
    /// open, won, lost, tie, declined or expired.
    var status: String

    var theme: Theme? { Themes.byID(world) }
    var worldName: String { theme?.name ?? world }
    /// The challenge's own course: the chosen world with a layout nobody has seen (same as the server's).
    var course: Course { Course(date: date, seed: divotHash("challenge:" + id), theme: theme) }
    var isOpen: Bool { status == "open" }
    var myTurn: Bool { isOpen && me.thru < 9 }
    var canDecline: Bool { isOpen && !mine && me.thru == 0 }
    /// Over, and you played all nine: it can be watched again shot by shot. (A hole you never played
    /// has no ball of yours to replay, and would put a fake score on the card.)
    var canWatch: Bool { ["won", "lost", "tie"].contains(status) && me.thru == 9 }

    /// Everyone, challenger first.
    var everyone: [Player] {
        players ?? [Player(id: "me", name: "You", host: mine, declined: false, thru: me.thru, strokes: me.strokes, toPar: me.toPar, cards: me.cards, place: nil, me: true),
                    Player(id: them.id, name: them.name, host: !mine, declined: status == "declined", thru: other.thru, strokes: other.strokes, toPar: other.toPar, cards: other.cards, place: nil, me: false)]
    }
    var isGroup: Bool { everyone.count > 2 }
    /// The others still playing (not declined).
    var rivals: [Player] { everyone.filter { !$0.me && !$0.declined } }
    /// "vs Ben", or "vs Ben, Cat and Dee" for a group.
    var title: String {
        let list = (isGroup ? rivals : everyone.filter { !$0.me }).map(\.name)
        return "vs " + (list.count > 3 ? "\(list.prefix(2).joined(separator: ", ")) and \(list.count - 2) more" : Challenge.names(list))
    }
    var host: String { everyone.first { $0.host }?.name ?? them.name }

    static func names(_ list: [String]) -> String {
        list.count < 2 ? list.joined() : list.dropLast().joined(separator: ", ") + " and " + list.last!
    }
    var endsAt: Date { Date(timeIntervalSince1970: expires / 1000) }
}

/// Talks to the server's /v1/challenges, keeps the list, and posts challenge holes (retrying when offline).
@MainActor @Observable
final class Challenges {
    static let shared = Challenges()

    private(set) var list: [Challenge] = []
    private(set) var loading = false
    private(set) var problem: String?

    /// Holes and shots of a challenge in play, so a closed app can't give a second try at a hole.
    struct Progress: Codable { var cards: [Int] = []; var shots: [[Double]] = [] }
    private struct Pending: Codable { var id: String; var hole: Int; var strokes: Int; var shots: [[Double]] }
    @ObservationIgnored private var progress: [String: Progress] = [:]
    @ObservationIgnored private var queue: [Pending] = []
    @ObservationIgnored private var flushing = false
    @ObservationIgnored private let defaults = UserDefaults.standard

    private init() {
        list = load("dd.ch.list") ?? []
        progress = load("dd.ch.progress") ?? [:]
        queue = load("dd.ch.queue") ?? []
    }

    var yourTurn: [Challenge] { list.filter(\.myTurn) }
    var waiting: [Challenge] { list.filter { $0.isOpen && !$0.myTurn } }
    var finished: [Challenge] { list.filter { !$0.isOpen } }

    func refresh() async {
        guard Leaderboard.shared.player != nil else { return }
        loading = true
        defer { loading = false }
        await flush()
        struct Res: Decodable { var challenges: [Challenge] }
        if let r: Res = await Leaderboard.shared.call("GET", "v1/challenges") {
            list = r.challenges
            problem = nil
            let live = Set(list.map(\.id))
            progress = progress.filter { live.contains($0.key) }
            save()
        } else {
            problem = Leaderboard.shared.lastError
        }
    }

    /// Most friends in one challenge (the server's limit too).
    static let maxFriends = 6

    /// Sends a challenge to one friend or a group. Returns it, or nil (see `problem`).
    func create(to friends: [Leaderboard.Friend], world: String) async -> Challenge? {
        struct Res: Decodable { var challenge: Challenge }
        // One friend goes as a plain id, which servers from before group challenges understand too.
        let to: Any = friends.count == 1 ? friends[0].id : friends.map(\.id)
        let body: [String: Any] = ["to": to, "world": world, "date": CourseDate.today()]
        guard let r: Res = await Leaderboard.shared.call("POST", "v1/challenges", body: body) else {
            problem = Leaderboard.shared.lastError
            return nil
        }
        problem = nil
        upsert(r.challenge)
        return r.challenge
    }

    func decline(_ c: Challenge) async {
        struct Res: Decodable { var challenge: Challenge }
        if let r: Res = await Leaderboard.shared.call("POST", "v1/challenges/\(c.id)/decline", body: [:]) { upsert(r.challenge) }
        else { problem = Leaderboard.shared.lastError }
    }

    func challenge(_ id: String) -> Challenge? { list.first { $0.id == id } }

    /// A friend's finished challenge hole: their shots, to fly their ball beside yours.
    struct HoleShots: Decodable { var id: String; var name: String; var strokes: Int; var shots: [[Double]] }

    /// Everyone else's shots on one challenge hole (1-based), for those who've played it already.
    /// Empty when offline, or from a server that doesn't have this yet.
    /// `all`: yours too (for watching a finished challenge again).
    func holeShots(_ id: String, hole: Int, all: Bool = false) async -> [HoleShots] {
        struct Res: Decodable { var players: [HoleShots] }
        let r: Res? = await Leaderboard.shared.call("GET", "v1/challenges/\(id)/holes/\(hole)" + (all ? "?all=1" : ""))
        return r?.players ?? []
    }

    // MARK: playing

    func progress(_ id: String) -> Progress { progress[id] ?? Progress() }

    func saveProgress(_ id: String, cards: [Int], shots: [[Double]]) {
        progress[id] = Progress(cards: cards, shots: shots)
        save()
    }

    /// Call when a challenge hole ends. `hole` is 0-based.
    func holeFinished(_ id: String, hole: Int, strokes: Int, shots: [[Double]]) {
        guard !shots.isEmpty, !queue.contains(where: { $0.id == id && $0.hole == hole + 1 }) else { return }
        queue.append(Pending(id: id, hole: hole + 1, strokes: strokes, shots: shots))
        save()
        Task { await flush() }
    }

    func flush() async {
        guard Leaderboard.shared.player != nil, !flushing else { return }
        flushing = true
        defer { flushing = false }
        struct Res: Decodable { var challenge: Challenge }
        while let p = queue.first {
            let body: [String: Any] = ["shots": p.shots, "strokes": p.strokes]
            let path = "v1/challenges/\(p.id)/holes/\(p.hole)"
            let (status, r): (Int, Res?) = await Leaderboard.shared.send("PUT", path, body: body)
            if Leaderboard.retryLater(status) { return }        // offline, server trouble, rate limit, sign-in trouble: try later
            if status == 426 { Leaderboard.shared.markTooOld(); return }   // keep it for after the update
            if let r { upsert(r.challenge) }
            else if !(200..<300).contains(status) {
                problem = "Hole \(p.hole) of the challenge didn't count: \(Leaderboard.shared.lastError ?? "refused (\(status))")"
                Leaderboard.shared.keepRefused(path: path, status: status, strokes: p.strokes, shots: p.shots)
            }
            queue.removeFirst()
            save()
        }
    }

    private func upsert(_ c: Challenge) {
        if let i = list.firstIndex(where: { $0.id == c.id }) { list[i] = c } else { list.insert(c, at: 0) }
        save()
    }

    private func load<T: Decodable>(_ key: String) -> T? {
        SavedData.load(T.self, key, defaults: defaults)
    }

    private func save() {
        let e = JSONEncoder()
        defaults.set(try? e.encode(list), forKey: "dd.ch.list")
        defaults.set(try? e.encode(progress), forKey: "dd.ch.progress")
        defaults.set(try? e.encode(queue), forKey: "dd.ch.queue")
    }
}

// MARK: - screens

/// The clubhouse card: what's waiting, or an invitation to challenge someone.
struct ChallengesCard: View {
    let onOpen: () -> Void
    private var ch: Challenges { Challenges.shared }

    var body: some View {
        Button(action: onOpen) {
            HStack(spacing: 12) {
                Image(systemName: "figure.golf").font(.system(size: 22, weight: .bold))
                    .frame(width: 40, height: 40)
                    .background(Ink.yellow, in: Circle())
                    .overlay(Circle().stroke(Ink.ink, lineWidth: 2.5))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 18, weight: .heavy, design: .rounded))
                    Text(subtitle).font(.system(size: 14, weight: .semibold, design: .rounded)).foregroundStyle(Ink.muted)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.system(size: 15, weight: .black))
            }
            .foregroundStyle(Ink.ink)
            .padding(.horizontal, 14).frame(minHeight: 64)
            .clay()
        }
        .buttonStyle(.plain)
        .task { await ch.refresh() }
    }

    private var title: String {
        let n = ch.yourTurn.count
        return n > 0 ? "\(n) challenge\(n == 1 ? "" : "s") waiting for you" : "Challenge a friend"
    }
    private var subtitle: String {
        if let c = ch.yourTurn.first { return "\(c.isGroup ? (c.mine ? "Your group" : "From \(c.host)") : c.them.name) · \(c.worldName)" }
        if let c = ch.waiting.first { return c.isGroup ? "Group on \(c.worldName)" : "Waiting on \(c.them.name)" }
        return "Same 9 holes, 24 hours, lowest score wins"
    }
}

struct ChallengesView: View {
    let game: Game
    let onPlay: () -> Void
    @State private var making = false
    private var ch: Challenges { Challenges.shared }
    private var lb: Leaderboard { Leaderboard.shared }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Pick up to \(Challenges.maxFriends) friends and a world. Everyone gets the same 9 holes and 24 hours to play them. Lowest score wins, and the winner gets the Champ badge.")
                    .font(.system(size: 15, weight: .semibold, design: .rounded)).foregroundStyle(Ink.muted)
                if lb.player == nil {
                    note("Pick a nickname on the leaderboard first, then add a friend.")
                } else if lb.friends.isEmpty {
                    note("Add a friend on the leaderboard first. Then you can challenge them here.")
                } else {
                    Button { making = true } label: {
                        Text("New challenge").font(.system(size: 20, weight: .black, design: .rounded))
                            .frame(maxWidth: .infinity, minHeight: 54)
                            .clay(Ink.yellow, radius: 16)
                    }
                    .buttonStyle(.plain)
                }
                if let p = ch.problem { note(p) }
                group("Your turn", ch.yourTurn)
                group("Waiting on them", ch.waiting)
                group("Finished", ch.finished)
                if ch.list.isEmpty && !ch.loading && lb.player != nil {
                    note("No challenges yet.")
                }
            }
            .padding(16).padding(.bottom, 24)
        }
        .foregroundStyle(Ink.ink)
        .background(Ink.cream.ignoresSafeArea())
        .navigationTitle("Challenges")
        .navigationBarTitleDisplayMode(.inline)   // a large title overlaps the text when an alert opens this page
        .refreshable { await reload() }
        .task { await reload() }
        .onChange(of: Push.shared.taps) { _, _ in making = false }
        .sheet(isPresented: $making) {
            NewChallengeView { c in
                making = false
                if let c { play(c) }
            }
            .presentationDetents([.large])
        }
    }

    private func reload() async {
        // Friends who added me since: without this the page could still say "add a friend first".
        await lb.refreshFriends()
        await ch.refresh()
        game.creditChallengeWins(ch.list)
        if !ch.yourTurn.isEmpty { Push.shared.ask() }
    }

    private func play(_ c: Challenge) {
        game.playChallenge(c)
        onPlay()
    }

    private func watch(_ c: Challenge) {
        game.watchChallenge(c)
        onPlay()
    }

    @ViewBuilder private func group(_ title: String, _ items: [Challenge]) -> some View {
        if !items.isEmpty {
            Text(title).font(.system(size: 19, weight: .black, design: .rounded)).padding(.top, 8)
            ForEach(items) { c in row(c) }
        }
    }

    private func row(_ c: Challenge) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(c.title).font(.system(size: 19, weight: .black, design: .rounded)).lineLimit(2)
                Spacer()
                Text(c.worldName).font(.system(size: 14, weight: .heavy, design: .rounded)).foregroundStyle(Ink.muted)
            }
            if c.isGroup {
                HStack { Text(c.mine ? "Your group" : "From \(c.host)").font(.system(size: 13, weight: .heavy, design: .rounded)).foregroundStyle(Ink.muted); Spacer(); ChallengeResult(c: c) }
                GroupTable(c: c)
            } else {
                HStack(spacing: 16) {
                    score("You", c.me)
                    score(c.them.name, c.other)
                    Spacer()
                    ChallengeResult(c: c)
                }
            }
            if c.canWatch {
                HStack {
                    Spacer()
                    Button { watch(c) } label: {
                        Label("Watch it again", systemImage: "play.fill")
                            .font(.system(size: 16, weight: .black, design: .rounded))
                            .padding(.horizontal, 18).frame(minHeight: 40)
                            .clay(Ink.card, radius: 12)
                    }
                    .buttonStyle(.plain)
                }
            }
            if c.isOpen {
                HStack {
                    Text(Self.timeLeft(c.endsAt)).font(.system(size: 13, weight: .heavy, design: .rounded)).foregroundStyle(Ink.muted)
                    Spacer()
                    if c.canDecline {
                        Button("Decline") { Task { await ch.decline(c) } }
                            .font(.system(size: 15, weight: .heavy, design: .rounded)).foregroundStyle(Ink.muted)
                    }
                    if c.myTurn {
                        Button { play(c) } label: {
                            Text(c.me.thru > 0 || ch.progress(c.id).cards.count > 0 || !ch.progress(c.id).shots.isEmpty ? "Resume" : "Play")
                                .font(.system(size: 16, weight: .black, design: .rounded))
                                .padding(.horizontal, 18).frame(minHeight: 40)
                                .clay(Ink.yellow, radius: 12)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(14)
        .clay()
    }

    private func score(_ who: String, _ s: Challenge.Side) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(who).font(.system(size: 12, weight: .heavy, design: .rounded)).foregroundStyle(Ink.muted).lineLimit(1)
            Text(s.thru == 0 ? "–" : Game.fmtPar(s.toPar)).font(.system(size: 22, weight: .black, design: .rounded))
            Text(s.thru == 9 ? "\(s.strokes) strokes" : "thru \(s.thru)").font(.system(size: 12, weight: .bold, design: .rounded))
        }
    }

    private func note(_ s: String) -> some View {
        Text(s).font(.system(size: 15, weight: .semibold, design: .rounded))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14).clay()
    }

    static func timeLeft(_ end: Date) -> String {
        let s = end.timeIntervalSinceNow
        if s <= 0 { return "Time's up" }
        let h = Int(s / 3600), m = Int(s.truncatingRemainder(dividingBy: 3600) / 60)
        return h > 0 ? "\(h)h \(m)m left" : "\(m)m left"
    }
}

/// "Won", "Lost", "Tie"... as a little chip.
struct ChallengeResult: View {
    let c: Challenge
    var body: some View {
        let (text, fill): (String, Color) = switch c.status {
        case "won": ("Won", Ink.yellow)
        case "lost": ("Lost", Color(hex: "#e4e1ea"))
        case "tie": ("Tie", Color(hex: "#f6dcb6"))
        case "declined": ("Declined", Color(hex: "#e4e1ea"))
        case "expired": ("Time ran out", Color(hex: "#e4e1ea"))
        default: (c.myTurn ? "Your turn" : "Their turn", Color(hex: "#7be0c3"))
        }
        HStack(spacing: 4) {
            if c.status == "won" { Image(systemName: "trophy.fill").font(.system(size: 13, weight: .bold)) }
            Text(text).font(.system(size: 14, weight: .black, design: .rounded))
        }
        .padding(.horizontal, 10).padding(.vertical, 5)
        .background(fill, in: Capsule())
        .overlay(Capsule().stroke(Ink.ink, lineWidth: 2))
    }
}

/// Pick one or more friends and a world, then send.
struct NewChallengeView: View {
    let done: (Challenge?) -> Void
    @State private var picked: [Leaderboard.Friend] = []
    @State private var world = Themes.forDate(CourseDate.today()).id
    @State private var sending = false
    @State private var sent: Challenge?
    private var lb: Leaderboard { Leaderboard.shared }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if let s = sent {
                        let who = Challenge.names(s.everyone.filter { !$0.me }.map(\.name))
                        Text("Challenge sent to \(who)!").font(.system(size: 24, weight: .black, design: .rounded))
                        Text(s.isGroup ? "They'll see it in Dimple, and get an alert if theirs are on. Everyone has 24 hours to play it. You'll hear as each of them finishes."
                                       : "\(who) will see it in Dimple, and get an alert if theirs are on. You both have 24 hours to play it.")
                            .font(.system(size: 15, weight: .semibold, design: .rounded)).foregroundStyle(Ink.muted)
                        big("Play it now") { done(s) }
                        Button("Later") { done(nil) }
                            .font(.system(size: 17, weight: .heavy, design: .rounded)).frame(maxWidth: .infinity, minHeight: 44)
                    } else {
                        HStack(alignment: .firstTextBaseline) {
                            Text("Who?").font(.system(size: 19, weight: .black, design: .rounded))
                            Spacer()
                            Text("Pick up to \(Challenges.maxFriends)").font(.system(size: 14, weight: .heavy, design: .rounded)).foregroundStyle(Ink.muted)
                        }
                        ForEach(lb.friends) { f in
                            let on = picked.contains(f)
                            pick(f.name, on: on) {
                                if on { picked.removeAll { $0 == f } }
                                else if picked.count < Challenges.maxFriends { picked.append(f) }
                            }
                            .opacity(!on && picked.count >= Challenges.maxFriends ? 0.5 : 1)
                        }
                        Text("Where?").font(.system(size: 19, weight: .black, design: .rounded)).padding(.top, 8)
                        ForEach(Themes.all, id: \.id) { th in
                            pick(th.name, on: world == th.id) { world = th.id }
                        }
                        if let p = Challenges.shared.problem { Text(p).font(.system(size: 14, weight: .semibold, design: .rounded)).foregroundStyle(Ink.muted) }
                    }
                }
                .padding(16).padding(.bottom, 24)
            }
            // The send button stays in reach below the list of worlds.
            .safeAreaInset(edge: .bottom) {
                if sent == nil {
                    big(sending ? "Sending…" : picked.isEmpty ? "Pick a friend" : picked.count == 1 ? "Challenge \(picked[0].name)" : "Challenge \(picked.count) friends") {
                        guard !picked.isEmpty, !sending else { return }
                        sending = true
                        Task {
                            sent = await Challenges.shared.create(to: picked, world: world)
                            if sent != nil { Push.shared.ask() }
                            sending = false
                        }
                    }
                    .opacity(picked.isEmpty ? 0.5 : 1)
                    .padding(.horizontal, 16).padding(.bottom, 8)
                    .background(Ink.cream.ignoresSafeArea())
                }
            }
            .foregroundStyle(Ink.ink)
            .background(Ink.cream.ignoresSafeArea())
            .navigationTitle("New challenge")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { done(nil) } } }
        }
        .tint(Ink.ink)
    }

    private func pick(_ title: String, on: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(title).font(.system(size: 17, weight: .heavy, design: .rounded))
                Spacer()
                if on { Image(systemName: "checkmark.circle.fill").font(.system(size: 20, weight: .bold)) }
            }
            .padding(.horizontal, 14).frame(minHeight: 50)
            .clay(on ? Ink.yellow : Ink.card, radius: 14)
        }
        .buttonStyle(.plain)
    }

    private func big(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(size: 20, weight: .black, design: .rounded))
                .frame(maxWidth: .infinity, minHeight: 54)
                .clay(Ink.yellow, radius: 16)
        }
        .buttonStyle(.plain)
        .padding(.top, 8)
    }
}

/// On the hole card during a challenge: "You +1 thru 4 · Ben +3 thru 9".
struct ChallengeLine: View {
    let game: Game
    let id: String

    var body: some View {
        let c = Challenges.shared.challenge(id)
        HStack(spacing: 8) {
            Image(systemName: "figure.golf").font(.system(size: 15, weight: .bold))
            if let c {
                // The hole-by-hole scores are on the card above; this line just says where it stands.
                let mine = game.cards.count, myPar = game.cards.reduce(0, +) - c.pars.prefix(mine).reduce(0, +)
                // `cards` comes from the server: never index past its end.
                let theirs = c.other.cards
                let both = min(mine, c.other.thru) == 0 ? nil : (0..<9).filter { $0 < game.cards.count && $0 < theirs.count && theirs[$0] != nil }
                let lead = both.map { ix in ix.reduce(0) { $0 + (theirs[$1] ?? 0) - game.cards[$1] } }
                if c.isOpen && c.isGroup {
                    // Where I'd place on score against par so far, among those who've started.
                    let going = c.rivals.filter { $0.thru > 0 }
                    let ahead = going.filter { $0.toPar < myPar }.count
                    Text(going.isEmpty ? "Nobody else has started" : mine == 0 ? "\(going.count) of \(c.rivals.count) friends have started"
                         : "You're \(Self.ordinal(ahead + 1)) of \(going.count + 1) so far")
                        .font(.system(size: 15, weight: .heavy, design: .rounded))
                } else if c.isOpen { Text(c.other.thru == 0 ? "\(c.them.name) hasn't started"
                     : lead == nil || both!.isEmpty ? "You \(Game.fmtPar(myPar)) · \(c.them.name) \(Game.fmtPar(c.other.toPar))"
                     : lead! == 0 ? "All square on the same holes"
                     : lead! > 0 ? "You're \(lead!) up on the same holes" : "\(c.them.name) is \(-lead!) up on the same holes")
                    .font(.system(size: 15, weight: .heavy, design: .rounded)) }
                if !c.isOpen { ChallengeResult(c: c) }
            }
        }
        .foregroundStyle(Ink.ink)
        .task {
            await Challenges.shared.flush()
            await Challenges.shared.refresh()
            game.creditChallengeWins(Challenges.shared.list)
        }
    }

    static func ordinal(_ n: Int) -> String {
        let suffix = (11...13).contains(n % 100) ? "th" : [1: "st", 2: "nd", 3: "rd"][n % 10] ?? "th"
        return "\(n)\(suffix)"
    }
}

/// A group challenge in the list: one line per player, best first, with place or progress.
struct GroupTable: View {
    let c: Challenge

    var body: some View {
        let rows = c.everyone.sorted { a, b in
            if a.declined != b.declined { return !a.declined }
            if (a.place ?? 99) != (b.place ?? 99) { return (a.place ?? 99) < (b.place ?? 99) }
            if (a.thru > 0) != (b.thru > 0) { return a.thru > 0 }
            return a.toPar != b.toPar ? a.toPar < b.toPar : a.thru > b.thru
        }
        VStack(spacing: 4) {
            ForEach(rows) { p in
                HStack(spacing: 8) {
                    Text(p.place == 1 ? "🏆" : p.place.map { ChallengeLine.ordinal($0) } ?? "")
                        .font(.system(size: 13, weight: .black, design: .rounded)).frame(width: 30, alignment: .leading)
                    Text(p.me ? "You" : p.name).font(.system(size: 16, weight: .heavy, design: .rounded)).lineLimit(1)
                    Spacer()
                    Text(p.declined ? "said no" : p.thru == 9 ? "\(p.strokes) strokes" : p.thru == 0 ? (c.isOpen ? "not started" : "didn't play") : (c.isOpen ? "thru \(p.thru)" : "didn't finish"))
                        .font(.system(size: 13, weight: .bold, design: .rounded)).foregroundStyle(Ink.muted)
                    Text(p.declined || p.thru == 0 ? "–" : Game.fmtPar(p.toPar))
                        .font(.system(size: 17, weight: .black, design: .rounded)).frame(width: 40, alignment: .trailing)
                }
                .opacity(p.declined ? 0.45 : 1)
            }
        }
    }
}
