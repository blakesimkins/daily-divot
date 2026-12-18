import SwiftUI
import DivotCore

/// The one tappable line on the hole card: "You're 3rd of 12 friends · 1 behind Sam".
struct StandingLine: View {
    let date: String
    let counted: Bool
    @State private var showBoard = false
    private var lb: Leaderboard { .shared }

    var body: some View {
        if lb.enabled {
            Button { showBoard = true } label: {
                HStack(spacing: 10) {
                    Image(systemName: "chart.bar.fill").font(.system(size: 17, weight: .bold))
                    Text(text)
                        .font(.system(size: 16, weight: .heavy, design: .rounded))
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "chevron.right").font(.system(size: 14, weight: .black))
                }
                .padding(.horizontal, 12)
                .frame(minHeight: 46)
                .background(Color(hex: "#e9f7ff"), in: RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(Ink.ink, lineWidth: 2))
            }
            .buttonStyle(.plain)
            .sheet(isPresented: $showBoard) { LeaderboardView(date: date) }
            .onChange(of: Push.shared.taps) { _, _ in showBoard = false }
        }
    }

    private var text: String {
        if lb.player == nil { return "Put your name on today's leaderboard" }
        if !counted { return "Practice round · your first round today counts" }
        guard let s = lb.standing else { return "Today's leaderboard" }
        if lb.friends.isEmpty { return "Add friends to see how you stack up" }
        var t = "You're \(Self.ordinal(s.rank)) of \(s.of) friends"
        if let a = s.ahead { t += a.by <= 0 ? " · tied with \(a.name)" : " · \(a.by) behind \(a.name)" }
        return t
    }

    static func ordinal(_ n: Int) -> String {
        let suffix = (11...13).contains(n % 100) ? "th" : ["th", "st", "nd", "rd", "th", "th", "th", "th", "th", "th"][n % 10]
        return "\(n)\(suffix)"
    }
}

/// End-of-round board (design A): Friends / Everyone list for today's course.
struct LeaderboardView: View {
    let date: String
    /// The day on show: starts on today's, and the arrows step back through past days' boards.
    @State private var day: String
    init(date: String) {
        self.date = date
        _day = State(initialValue: date)
    }
    /// First day anyone played (no boards before it).
    private static let firstDay = "2026-12-14"
    @Environment(\.dismiss) private var dismiss
    // Open on Everyone until you have friends, so there's always someone to see.
    @State private var everyone = Leaderboard.shared.friends.isEmpty
    @State private var board: Leaderboard.Board?
    @State private var loading = false
    @State private var showFriends = false
    @State private var added: Set<String> = []
    @State private var note: String?
    private var lb: Leaderboard { .shared }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(Self.niceDate(day)) · \(Themes.forDate(day).name)".uppercased())
                    .font(.system(size: 13, weight: .heavy, design: .rounded)).foregroundStyle(Ink.muted)
                HStack(spacing: 6) {
                    Text(day == date ? "Today's leaderboard" : Self.dayTitle(day, today: date))
                        .font(.system(size: 30, weight: .black, design: .rounded))
                        .lineLimit(1).minimumScaleFactor(0.6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    dayArrow("chevron.left", enabled: day > Self.firstDay) { day = Self.shift(day, -1) }
                    dayArrow("chevron.right", enabled: day < date) { day = Self.shift(day, 1) }
                }
            }
            if lb.player == nil {
                NicknameForm()
                Spacer()
            } else {
                tabs
                list
                if let p = lb.postProblem, note == nil {
                    Text(p).font(.system(size: 14, weight: .bold, design: .rounded)).foregroundStyle(Color(hex: "#c0392b"))
                }
                if let note { Text(note).font(.system(size: 14, weight: .bold, design: .rounded)).foregroundStyle(Ink.muted) }
                buttons
            }
        }
        .foregroundStyle(Ink.ink)
        .padding(.horizontal, 18)
        .padding(.top, 28)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color(hex: "#bfe8ff").ignoresSafeArea())
        .preferredColorScheme(.light)
        .task(id: "\(everyone) \(day)") {
            // Load now, then keep it fresh every 10 seconds while the board is open.
            await load()
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(10))
                if Task.isCancelled { break }
                await load()
            }
        }
        .onChange(of: everyone) { _, _ in board = nil }
        .onChange(of: day) { _, _ in board = nil }
        .onChange(of: lb.player) { _, _ in Task { await load() } }
    }

    private var tabs: some View {
        HStack(spacing: 4) {
            tab("Friends", on: !everyone) { everyone = false }
            tab("Everyone", on: everyone) { everyone = true }
        }
        .padding(4)
        .background(.white, in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(Ink.ink, lineWidth: 3))
    }

    private func tab(_ title: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 16, weight: .black, design: .rounded))
                .frame(maxWidth: .infinity, minHeight: 44)
                .foregroundStyle(on ? .white : Ink.ink)
                .background(on ? Ink.ink : .clear, in: RoundedRectangle(cornerRadius: 13))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private var list: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                if let rows = board?.rows, !rows.isEmpty {
                    ForEach(rows) { row($0) }
                } else {
                    Text(loading ? "Loading…" : board == nil ? (lb.lastError ?? "Loading…") : day != date ? (everyone ? "Nobody played this day." : "No friends played this day.") : everyone ? "Nobody has teed off yet today. Be first." : "No friends have played today yet.")
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                        .foregroundStyle(Ink.muted)
                        .padding(.vertical, 30)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
        }
        .frame(maxHeight: .infinity)
        .background(Ink.card, in: RoundedRectangle(cornerRadius: 24))
        .overlay(RoundedRectangle(cornerRadius: 24).stroke(Ink.ink, lineWidth: 3))
        .background(RoundedRectangle(cornerRadius: 24).fill(Ink.ink).offset(y: 6))
        .refreshable { await load() }
    }

    private func row(_ r: Leaderboard.Row) -> some View {
        HStack(spacing: 10) {
            Text("\(r.rank)").font(.system(size: 15, weight: .black, design: .rounded)).foregroundStyle(Ink.muted).frame(width: 30, alignment: .trailing)
            // Their golfer face (mine from this phone, so a new pick shows at once); a coloured ball if they haven't picked.
            if let g = Golfer.find(r.me ? Golfer.saved : r.golfer) {
                GolferFace(id: g.id, size: 36)
            } else {
                Circle()
                    .fill(RadialGradient(colors: [.white, Self.color(for: r.id)], center: UnitPoint(x: 0.35, y: 0.3), startRadius: 1, endRadius: 12))
                    .frame(width: 22, height: 22)
                    .overlay(Circle().stroke(Ink.ink, lineWidth: 2))
                    .frame(width: 36, height: 36)
            }
            VStack(alignment: .leading, spacing: 0) {
                Text(r.me ? "You" : r.name).font(.system(size: 17, weight: .heavy, design: .rounded)).lineLimit(1)
                Text(sub(r)).font(.system(size: 13, weight: .semibold, design: .rounded)).foregroundStyle(Ink.muted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if everyone && !r.me && !r.friend && !added.contains(r.id) {
                Button { Task { await addFromBoard(r) } } label: {
                    Image(systemName: "person.badge.plus").font(.system(size: 17, weight: .bold))
                        .frame(width: 40, height: 40)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Add \(r.name) as a friend")
            }
            Text(Game.fmtPar(r.toPar))
                .font(.system(size: 22, weight: .black, design: .rounded))
                .foregroundStyle(r.toPar < 0 ? Color(hex: "#d1243f") : Ink.ink)
                .frame(minWidth: 40, alignment: .trailing)
        }
        .padding(.vertical, 9)
        .padding(.horizontal, 8)
        .background(r.me ? Color(hex: "#fff1b8") : .clear, in: RoundedRectangle(cornerRadius: 14))
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color(hex: "#e3d8c4")).frame(height: 2).padding(.horizontal, 4)
        }
    }

    private func sub(_ r: Leaderboard.Row) -> String {
        var s = r.done ? "F · \(r.strokes) strokes" : "thru \(r.thru)"
        if everyone && (r.friend || added.contains(r.id)) { s += " · friend" }
        return s
    }

    private var buttons: some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                Button { showFriends = true } label: {
                    chunky(lb.friends.isEmpty ? "Add friends" : "Friends (\(lb.friends.count))", fill: Ink.yellow, text: Ink.ink)
                }
                .buttonStyle(.plain)
                Button { dismiss() } label: { chunky("Done", fill: Color(hex: "#ff4d6d"), text: .white) }
                    .buttonStyle(.plain)
            }
        }
        .sheet(isPresented: $showFriends, onDismiss: { Task { await load() } }) { FriendsView() }
    }

    private func chunky(_ title: String, fill: Color, text: Color) -> some View {
        Text(title)
            .font(.system(size: 17, weight: .black, design: .rounded))
            .foregroundStyle(text)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(fill, in: RoundedRectangle(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(Ink.ink, lineWidth: 3))
            .background(RoundedRectangle(cornerRadius: 18).fill(Ink.ink).offset(y: 4))
    }

    private func load() async {
        guard lb.player != nil else { return }
        loading = true
        await lb.flush()
        if let code = lb.pendingFriendCode {
            lb.pendingFriendCode = nil
            if let name = await lb.addFriend(code: code) { note = "\(name) is now your friend." }
        }
        // Keep the last good board if this refresh failed or was interrupted.
        if let b = await lb.board(date: day, everyone: everyone) { board = b }
        loading = false
    }

    private func addFromBoard(_ r: Leaderboard.Row) async {
        if let name = await lb.addFriend(id: r.id) { added.insert(r.id); note = "\(name) is now your friend." }
        else { note = lb.lastError ?? "Couldn't add \(r.name)." }
    }

    static func color(for id: String) -> Color {
        let colors = ["#3a86ff", "#c39bff", "#ff4d6d", "#ff9f1c", "#2ec4b6", "#ffd23f", "#7ad86a", "#ff8fa3"]
        let h = id.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xffff }
        return Color(hex: colors[h % colors.count])
    }

    private func dayArrow(_ icon: String, enabled: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 18, weight: .black))
                .frame(width: 44, height: 44)
                .background(.white, in: Circle())
                .overlay(Circle().stroke(Ink.ink, lineWidth: 2.5))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.3)
        .accessibilityLabel(icon == "chevron.left" ? "Previous day" : "Next day")
    }

    /// "Yesterday" or "Mon Dec 14".
    static func dayTitle(_ s: String, today: String) -> String {
        shift(today, -1) == s ? "Yesterday" : niceDate(s)
    }

    /// The course day `n` days after `s` (both "yyyy-MM-dd").
    static func shift(_ s: String, _ n: Int) -> String {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd"
        guard let d = f.date(from: s) else { return s }
        return f.string(from: d.addingTimeInterval(Double(n) * 86400))
    }

    static func niceDate(_ s: String) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        guard let d = f.date(from: s) else { return s }
        f.dateFormat = "EEE MMM d"
        return f.string(from: d)
    }
}

/// First time only: pick the name friends will see.
struct NicknameForm: View {
    @State private var name = ""
    @State private var busy = false
    @FocusState private var focused: Bool
    private var lb: Leaderboard { .shared }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Pick a nickname").font(.system(size: 22, weight: .black, design: .rounded))
            Text("It's the name your friends and everyone else see. No sign-up needed.")
                .font(.system(size: 15, weight: .semibold, design: .rounded)).foregroundStyle(Ink.muted)
            TextField("", text: $name, prompt: Text("e.g. Sandtrap Sam").foregroundStyle(Ink.muted))
                .foregroundStyle(Ink.ink)
                .font(.system(size: 20, weight: .bold, design: .rounded))
                .textInputAutocapitalization(.words)
                .autocorrectionDisabled()
                .focused($focused)
                .padding(14)
                .background(.white, in: RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(Ink.ink, lineWidth: 2))
                .onChange(of: name) { _, v in if v.count > 16 { name = String(v.prefix(16)) } }
            if let e = lb.lastError, !busy { Text(e).font(.system(size: 14, weight: .bold, design: .rounded)).foregroundStyle(Color(hex: "#d1243f")) }
            Button {
                busy = true
                Task { _ = await lb.createPlayer(name: name); busy = false }
            } label: {
                Text(busy ? "Joining…" : "Join the leaderboard")
                    .font(.system(size: 18, weight: .black, design: .rounded))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .background(Color(hex: "#ff4d6d"), in: RoundedRectangle(cornerRadius: 18))
                    .overlay(RoundedRectangle(cornerRadius: 18).stroke(Ink.ink, lineWidth: 3))
            }
            .buttonStyle(.plain)
            .disabled(busy || name.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        .padding(18)
        .background(Ink.card, in: RoundedRectangle(cornerRadius: 24))
        .overlay(RoundedRectangle(cornerRadius: 24).stroke(Ink.ink, lineWidth: 3))
        .onAppear { focused = true }
    }
}

/// Find people by nickname (or friend code), add them, and remove friends.
struct FriendsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var results: [Leaderboard.Found] = []
    @State private var searching = false
    @State private var note: String?
    @State private var removed: Leaderboard.Friend?
    @FocusState private var focused: Bool
    private var lb: Leaderboard { .shared }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        Image(systemName: "magnifyingglass").foregroundStyle(Ink.muted)
                        TextField("", text: $query, prompt: Text("Search by nickname or code").foregroundStyle(Ink.muted))
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .focused($focused)
                            .submitLabel(.search)
                    }
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                    if [Character](query.trimmingCharacters(in: .whitespaces)).count >= 2 {
                        if results.isEmpty {
                            Text(searching ? "Searching…" : "No one called that yet.")
                                .foregroundStyle(Ink.muted)
                        }
                        ForEach(results) { f in
                            HStack {
                                Text(f.name).font(.system(size: 18, weight: .heavy, design: .rounded))
                                Spacer()
                                if f.friend || lb.friends.contains(where: { $0.id == f.id }) {
                                    Label("Friend", systemImage: "checkmark").foregroundStyle(Ink.muted)
                                } else {
                                    Button("Add") { Task { await add(f) } }
                                        .buttonStyle(.borderedProminent)
                                        .tint(Color(hex: "#ff4d6d"))
                                }
                            }
                            .font(.system(size: 16, weight: .heavy, design: .rounded))
                        }
                    }
                } footer: {
                    if let note { Text(note).font(.system(size: 14, weight: .bold, design: .rounded)) }
                }

                Section("Your friends") {
                    if lb.friends.isEmpty {
                        Text("No friends yet. Search above, or share your invite.").foregroundStyle(Ink.muted)
                    }
                    ForEach(lb.friends) { f in
                        HStack {
                            GolferFace(id: f.golfer, size: 34)
                            Text(f.name).font(.system(size: 18, weight: .heavy, design: .rounded))
                            Spacer()
                            Button { Task { await remove(f) } } label: {
                                Image(systemName: "xmark.circle.fill").font(.system(size: 22)).foregroundStyle(Ink.muted)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Remove \(f.name)")
                        }
                    }
                    if let r = removed {
                        Button("Undo: add \(r.name) back") { Task { _ = await lb.addFriend(id: r.id); removed = nil } }
                            .font(.system(size: 15, weight: .heavy, design: .rounded))
                    }
                }

                Section {
                    if let url = lb.inviteURL {
                        ShareLink(item: url, message: Text("Play today's Dimple course with me. Search for \(lb.player?.name ?? "me") or use my code \(lb.player?.code ?? "").")) {
                            Label("Invite a friend", systemImage: "square.and.arrow.up")
                        }
                    }
                } footer: {
                    Text("Your nickname is \(lb.player?.name ?? "") · your code is \(lb.player?.code ?? "")")
                }
            }
            .font(.system(size: 16, weight: .semibold, design: .rounded))
            .foregroundStyle(Ink.ink)
            .tint(Color(hex: "#d1243f"))
            // Same bright look as the leaderboard, even when the phone is in dark mode.
            .scrollContentBackground(.hidden)
            .background(Color(hex: "#bfe8ff").ignoresSafeArea())
            .navigationTitle("Friends")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .task(id: query) {
                let q = query.trimmingCharacters(in: .whitespaces)
                guard [Character](q).count >= 2 else { results = []; return }
                searching = true
                try? await Task.sleep(for: .milliseconds(300))   // wait for typing to pause
                if Task.isCancelled { return }
                results = await lb.search(q)
                searching = false
            }
            .task { await lb.refreshFriends() }
        }
        .preferredColorScheme(.light)
    }

    private func add(_ f: Leaderboard.Found) async {
        if let name = await lb.addFriend(id: f.id) {
            note = "\(name) is now your friend."
            if let i = results.firstIndex(of: f) { results[i].friend = true }
        } else {
            note = lb.lastError ?? "Couldn't add \(f.name)."
        }
    }

    private func remove(_ f: Leaderboard.Friend) async {
        await lb.removeFriend(f)
        removed = f
        note = nil
        if let i = results.firstIndex(where: { $0.id == f.id }) { results[i].friend = false }
    }
}
