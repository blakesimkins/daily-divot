import SwiftUI
import DivotCore

/// Badges: little trophies for things done in play (a hole in one, hitting the pin, a streak).
/// Looks and bragging only: nothing here changes how the ball flies. Kept on the phone.
enum Badge: String, CaseIterable, Identifiable, Codable {
    // Shots
    case ace, flagHit, chipIn, longPutt, dart
    // Holes
    case birdie, eagle
    // Rounds
    case firstNine, underPar, cleanCard, regular, grinder, worldTour
    // Daily streak
    case streak3, streak7, streak30
    // Friends
    case champ

    var id: String { rawValue }

    var name: String {
        switch self {
        case .ace: return "Ace"
        case .flagHit: return "Flag Hit"
        case .chipIn: return "Chip-in"
        case .longPutt: return "Long Bomb"
        case .dart: return "Dart"
        case .birdie: return "Birdie"
        case .eagle: return "Eagle"
        case .firstNine: return "First Nine"
        case .underPar: return "Under Par"
        case .cleanCard: return "Clean Card"
        case .regular: return "Regular"
        case .grinder: return "Grinder"
        case .worldTour: return "World Tour"
        case .streak3: return "On a Roll"
        case .streak7: return "Hot Week"
        case .streak30: return "Every Day"
        case .champ: return "Champ"
        }
    }

    /// How to earn it, in a few words.
    var how: String {
        switch self {
        case .ace: return "Make a hole in one"
        case .flagHit: return "Hit the flagstick"
        case .chipIn: return "Hole out with a driver or iron"
        case .longPutt: return "Sink a putt from 10+ yards"
        case .dart: return "Stop a 40+ yard shot within 3 yards"
        case .birdie: return "Make a birdie"
        case .eagle: return "Make an eagle"
        case .firstNine: return "Finish a round"
        case .underPar: return "Finish a round under par"
        case .cleanCard: return "Finish a round with no bogeys"
        case .regular: return "Finish 3 rounds"
        case .grinder: return "Play 27 holes"
        case .worldTour: return "Finish a round in every world"
        case .streak3: return "Finish today's course 3 days in a row"
        case .streak7: return "Finish today's course 7 days in a row"
        case .streak30: return "Finish today's course 30 days in a row"
        case .champ: return "Win a challenge against a friend"
        }
    }

    var symbol: String {
        switch self {
        case .ace: return "star.fill"
        case .flagHit: return "flag.fill"
        case .chipIn: return "sparkles"
        case .longPutt: return "arrow.forward.to.line"
        case .dart: return "scope"
        case .birdie: return "bird.fill"
        case .eagle: return "crown.fill"
        case .firstNine: return "figure.golf"
        case .underPar: return "arrow.down.circle.fill"
        case .cleanCard: return "checkmark.seal.fill"
        case .regular: return "repeat"
        case .grinder: return "figure.walk"
        case .worldTour: return "globe.americas.fill"
        case .streak3, .streak7, .streak30: return "flame.fill"
        case .champ: return "trophy.fill"
        }
    }

    /// The medal's color once earned.
    var color: Color {
        switch self {
        case .ace, .eagle, .streak30, .worldTour, .champ: return Color(hex: "#ffd23f")
        case .flagHit, .streak3, .streak7: return Color(hex: "#ff6b2c")
        case .chipIn, .dart, .longPutt: return Color(hex: "#7be0c3")
        case .birdie, .underPar, .cleanCard: return Color(hex: "#8fb8ff")
        case .firstNine, .regular, .grinder: return Color(hex: "#f6dcb6")
        }
    }

    /// Club looks this badge unlocks (the same goals the club styles already use).
    var clubReward: ClubStyle? {
        switch self {
        case .birdie: return .gold
        case .regular: return .vintage
        case .grinder: return .neon
        case .eagle: return .midnight
        default: return nil
        }
    }
}

/// Which badges the player has, when each was first earned, and how many times.
struct BadgeBook: Codable, Equatable {
    struct Entry: Codable, Equatable { var first: String; var count: Int }
    private(set) var entries: [String: Entry] = [:]
    /// Worlds (theme ids) with a finished round, for World Tour.
    var worldsFinished: Set<String> = []
    /// Challenges already counted for Champ (optional so older saved books still load).
    var champs: Set<String>?

    func has(_ b: Badge) -> Bool { entries[b.rawValue] != nil }
    func entry(_ b: Badge) -> Entry? { entries[b.rawValue] }
    var earnedCount: Int { Badge.allCases.filter(has).count }

    /// Records the badge. Returns true the first time it's earned.
    @discardableResult
    mutating func earn(_ b: Badge, on date: String) -> Bool {
        if var e = entries[b.rawValue] {
            e.count += 1
            entries[b.rawValue] = e
            return false
        }
        entries[b.rawValue] = Entry(first: date, count: 1)
        return true
    }

    /// Gives badges for things done before badges existed (so a birdie from last week still counts).
    mutating func backfill(from s: PlayerStats, on date: String) {
        if s.birdies > 0, !has(.birdie) { earn(.birdie, on: date) }
        if s.eagles > 0, !has(.eagle) { earn(.eagle, on: date) }
        if s.rounds > 0, !has(.firstNine) { earn(.firstNine, on: date) }
        if s.rounds >= 3, !has(.regular) { earn(.regular, on: date) }
        if s.holes >= 27, !has(.grinder) { earn(.grinder, on: date) }
        let best = s.bestStreak ?? 0
        if best >= 3, !has(.streak3) { earn(.streak3, on: date) }
        if best >= 7, !has(.streak7) { earn(.streak7, on: date) }
        if best >= 30, !has(.streak30) { earn(.streak30, on: date) }
    }

    static func load() -> BadgeBook {
        if let d = UserDefaults.standard.data(forKey: "dd.badges"), let v = try? JSONDecoder().decode(BadgeBook.self, from: d) { return v }
        return BadgeBook()
    }
    func save() {
        if let d = try? JSONEncoder().encode(self) { UserDefaults.standard.set(d, forKey: "dd.badges") }
    }
}

/// A round medal with the badge's symbol; grey with a lock until earned.
struct BadgeMedal: View {
    let badge: Badge
    var earned = true
    var size: CGFloat = 64

    var body: some View {
        ZStack {
            Circle().fill(Ink.ink).offset(y: size * 0.06)
            Circle().fill(earned ? badge.color : Color(hex: "#e4e1ea"))
            Circle().stroke(Ink.ink, lineWidth: max(2, size * 0.05))
            Image(systemName: badge.symbol)
                .font(.system(size: size * 0.42, weight: .bold))
                .foregroundStyle(earned ? Ink.ink : Ink.ink.opacity(0.25))
            if !earned {
                Image(systemName: "lock.fill")
                    .font(.system(size: size * 0.22, weight: .bold))
                    .foregroundStyle(Ink.ink)
                    .padding(size * 0.06)
                    .background(Ink.card, in: Circle())
                    .overlay(Circle().stroke(Ink.ink, lineWidth: 1.5))
                    .offset(x: size * 0.34, y: size * 0.34)
            }
        }
        .frame(width: size, height: size)
    }
}

/// The menu's Badges screen: every badge, earned ones in color.
struct BadgesView: View {
    let game: Game

    var body: some View {
        let book = game.badges
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("\(book.earnedCount) of \(Badge.allCases.count) earned")
                    .font(.system(size: 17, weight: .black, design: .rounded))
                    .foregroundStyle(Ink.muted)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top), count: 3), spacing: 20) {
                    ForEach(Badge.allCases) { b in
                        let e = book.entry(b)
                        VStack(spacing: 6) {
                            BadgeMedal(badge: b, earned: e != nil)
                            Text(b.name).font(.system(size: 14, weight: .black, design: .rounded))
                            Text(b.how).font(.system(size: 11, weight: .medium, design: .rounded))
                                .foregroundStyle(Ink.muted).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                            if let e {
                                Text(e.count > 1 ? "×\(e.count) · first \(BadgesView.shortDate(e.first))" : BadgesView.shortDate(e.first))
                                    .font(.system(size: 11, weight: .heavy, design: .rounded)).multilineTextAlignment(.center)
                            } else if let c = b.clubReward {
                                Text("Unlocks \(c.name) clubs").font(.system(size: 11, weight: .heavy, design: .rounded)).multilineTextAlignment(.center)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .top)
                    }
                }
            }
            .padding(20)
        }
        .foregroundStyle(Ink.ink)
        .background(Ink.card)
        .navigationTitle("Badges")
    }

    /// "2026-12-15" -> "Dec 15".
    static func shortDate(_ s: String) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        guard let d = f.date(from: s) else { return s }
        return d.formatted(.dateTime.month(.abbreviated).day())
    }
}

/// "New badge" row on the hole card, for each badge first earned on the hole just played.
struct NewBadgesRow: View {
    let badges: [Badge]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(badges) { b in
                HStack(spacing: 10) {
                    BadgeMedal(badge: b, size: 40)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("New badge: \(b.name)").font(.system(size: 17, weight: .black, design: .rounded))
                        Text(b.how).font(.system(size: 13, weight: .medium, design: .rounded)).foregroundStyle(Ink.muted)
                    }
                    if let g = b.golfer {
                        Spacer(minLength: 4)
                        VStack(spacing: 0) {
                            GolferFace(id: g.id, size: 40)
                            Text("New golfer").font(.system(size: 10, weight: .heavy, design: .rounded)).foregroundStyle(Ink.muted)
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Unlocks the golfer \(g.name)")
                    }
                }
            }
        }
    }
}
