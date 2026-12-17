import SwiftUI
import DivotCore

/// A friend challenge: two players, one world, the same 9 holes, 24 hours to play them.
/// Holes are checked on the server by replaying their shots, just like the daily leaderboard.
struct Challenge: Codable, Identifiable, Equatable {
    struct Side: Codable, Equatable {
        var thru: Int
        var strokes: Int
        var toPar: Int
        var cards: [Int?]
    }
    struct Who: Codable, Equatable { var id: String; var name: String }

    var id: String
    var world: String
    var date: String
    var created: Double
    var expires: Double
    /// I sent it (otherwise a friend challenged me).
    var mine: Bool
    var them: Who
    var me: Side
    var other: Side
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

    /// Sends a challenge. Returns it, or nil (see `problem`).
    func create(to friend: Leaderboard.Friend, world: String) async -> Challenge? {
        struct Res: Decodable { var challenge: Challenge }
        let body: [String: Any] = ["to": friend.id, "world": world, "date": CourseDate.today()]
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
            let (status, r): (Int, Res?) = await Leaderboard.shared.send("PUT", "v1/challenges/\(p.id)/holes/\(p.hole)", body: body)
            if status == 0 || status >= 500 { return }          // offline or server trouble: try later
            if let r { upsert(r.challenge) }
            else { problem = "Hole \(p.hole) of the challenge didn't count: \(Leaderboard.shared.lastError ?? "refused (\(status))")" }
            queue.removeFirst()
            save()
        }
    }

    private func upsert(_ c: Challenge) {
        if let i = list.firstIndex(where: { $0.id == c.id }) { list[i] = c } else { list.insert(c, at: 0) }
        save()
    }

    private func load<T: Decodable>(_ key: String) -> T? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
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
        if let c = ch.yourTurn.first { return "\(c.them.name) · \(c.worldName)" }
        if let c = ch.waiting.first { return "Waiting on \(c.them.name)" }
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
                Text("Pick a friend and a world. You both get the same 9 holes and 24 hours to play them. Lowest score wins, and the winner gets the Champ badge.")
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
        await ch.refresh()
        game.creditChallengeWins(ch.list)
        if !ch.yourTurn.isEmpty { Push.shared.ask() }
    }

    private func play(_ c: Challenge) {
        game.playChallenge(c)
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
                Text("vs \(c.them.name)").font(.system(size: 19, weight: .black, design: .rounded))
                Spacer()
                Text(c.worldName).font(.system(size: 14, weight: .heavy, design: .rounded)).foregroundStyle(Ink.muted)
            }
            HStack(spacing: 16) {
                score("You", c.me)
                score(c.them.name, c.other)
                Spacer()
                ChallengeResult(c: c)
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

/// Pick a friend and a world, then send.
struct NewChallengeView: View {
    let done: (Challenge?) -> Void
    @State private var friend: Leaderboard.Friend?
    @State private var world = Themes.forDate(CourseDate.today()).id
    @State private var sending = false
    @State private var sent: Challenge?
    private var lb: Leaderboard { Leaderboard.shared }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if let s = sent {
                        Text("Challenge sent to \(s.them.name)!").font(.system(size: 24, weight: .black, design: .rounded))
                        Text("\(s.them.name) will see it in Dimple, and get an alert if theirs are on. You both have 24 hours to play it.")
                            .font(.system(size: 15, weight: .semibold, design: .rounded)).foregroundStyle(Ink.muted)
                        big("Play it now") { done(s) }
                        Button("Later") { done(nil) }
                            .font(.system(size: 17, weight: .heavy, design: .rounded)).frame(maxWidth: .infinity, minHeight: 44)
                    } else {
                        Text("Who?").font(.system(size: 19, weight: .black, design: .rounded))
                        ForEach(lb.friends) { f in
                            pick(f.name, on: friend == f) { friend = f }
                        }
                        Text("Where?").font(.system(size: 19, weight: .black, design: .rounded)).padding(.top, 8)
                        ForEach(Themes.all, id: \.id) { th in
                            pick(th.name, on: world == th.id) { world = th.id }
                        }
                        if let p = Challenges.shared.problem { Text(p).font(.system(size: 14, weight: .semibold, design: .rounded)).foregroundStyle(Ink.muted) }
                        big(sending ? "Sending…" : friend.map { "Challenge \($0.name)" } ?? "Pick a friend") {
                            guard let f = friend, !sending else { return }
                            sending = true
                            Task {
                                sent = await Challenges.shared.create(to: f, world: world)
                                if sent != nil { Push.shared.ask() }
                                sending = false
                            }
                        }
                        .opacity(friend == nil ? 0.5 : 1)
                    }
                }
                .padding(16).padding(.bottom, 24)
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
                let both = min(mine, c.other.thru) == 0 ? nil : (0..<9).filter { $0 < game.cards.count && c.other.cards[$0] != nil }
                let lead = both.map { ix in ix.reduce(0) { $0 + c.other.cards[$1]! - game.cards[$1] } }
                if c.isOpen { Text(c.other.thru == 0 ? "\(c.them.name) hasn't started"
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
}
