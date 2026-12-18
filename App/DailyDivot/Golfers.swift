import SwiftUI

/// Golfer faces. Looks only: every golfer swings exactly the same, so the daily stays a fair race.
/// Your golfer shows next to your name on the leaderboard and pops up beside the comic words in play.
/// The faces are drawn by tools/avatars (images `golfer-<id>` in the asset catalog); the cast is GolferCast.swift.
struct Golfer: Identifiable, Hashable {
    enum Shelf: Hashable {
        /// Ready from day one.
        case free
        /// Unlocked by earning this badge. Can't be bought.
        case badge(Badge)
        /// The premium shelf. Not for sale yet, so shown locked as "Coming soon".
        case shop
    }

    let id: String
    let name: String
    let bio: String
    let shelf: Shelf

    var image: String { "golfer-" + id }

    /// Everyone starts as Rook until they pick.
    static let standard = "rook"
    static let defaultsKey = "dd.golfer"

    static func find(_ id: String?) -> Golfer? {
        guard let id else { return nil }
        return all.first { $0.id == id }
    }

    /// The golfer saved on this phone.
    static var saved: String { UserDefaults.standard.string(forKey: defaultsKey) ?? standard }

    func unlocked(_ badges: BadgeBook) -> Bool {
        switch shelf {
        case .free: return true
        case .badge(let b): return badges.has(b)
        case .shop: return false
        }
    }

    /// Shown under a locked golfer.
    var unlockHint: String {
        switch shelf {
        case .free: return ""
        case .badge(let b): return "Earn " + b.name
        case .shop: return "Coming soon"
        }
    }
}

extension Badge {
    /// The golfer this badge unlocks, if any.
    var golfer: Golfer? { Golfer.all.first { $0.shelf == .badge(self) } }
}

/// A golfer's round face. Unknown or missing ids (a friend on an older app) get a plain ball.
struct GolferFace: View {
    let id: String?
    var size: CGFloat = 44

    var body: some View {
        Group {
            if let g = Golfer.find(id) {
                Image(g.image).resizable().interpolation(.high).scaledToFit()
                    .accessibilityLabel(g.name)
            } else {
                Circle()
                    .fill(RadialGradient(colors: [.white, Color(hex: "#d4d8e4")], center: UnitPoint(x: 0.35, y: 0.3), startRadius: 1, endRadius: size * 0.6))
                    .overlay(Circle().stroke(Ink.ink, lineWidth: max(1.5, size / 22)))
                    .accessibilityHidden(true)
            }
        }
        .frame(width: size, height: size)
    }
}

/// The golfer picker in the bag: free, earned and shop shelves.
struct GolferShelves: View {
    let game: Game

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            shelf("Free", Golfer.all.filter { $0.shelf == .free })
            shelf("Earned with badges", Golfer.all.filter { if case .badge = $0.shelf { return true }; return false })
            shelf("Shop", Golfer.all.filter { $0.shelf == .shop })
        }
    }

    private func shelf(_ title: String, _ list: [Golfer]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.system(size: 16, weight: .heavy, design: .rounded)).foregroundStyle(Ink.muted)
                Spacer()
                Text("\(list.filter { $0.unlocked(game.badges) }.count) of \(list.count)")
                    .font(.system(size: 14, weight: .heavy, design: .rounded)).foregroundStyle(Ink.muted)
            }
            .padding(.horizontal, 20).padding(.top, 12)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
                ForEach(list) { g in cell(g) }
            }
            .padding(.horizontal, 16)
        }
    }

    private func cell(_ g: Golfer) -> some View {
        let open = g.unlocked(game.badges)
        let on = game.golfer == g.id
        return Button { if open { game.golfer = g.id; Haptics.tick() } } label: {
            VStack(spacing: 3) {
                GolferFace(id: g.id, size: 58)
                    .saturation(open ? 1 : 0)
                    .opacity(open ? 1 : 0.45)
                    .overlay(alignment: .bottomTrailing) {
                        if !open {
                            Image(systemName: "lock.fill").font(.system(size: 11, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: 22, height: 22)
                                .background(Ink.ink, in: Circle())
                        }
                    }
                Text(g.name).font(.system(size: 13, weight: .heavy, design: .rounded))
                    .lineLimit(1).minimumScaleFactor(0.7)
                if !open {
                    Text(g.unlockHint).font(.system(size: 10, weight: .bold, design: .rounded)).foregroundStyle(Ink.muted)
                        .lineLimit(2).multilineTextAlignment(.center).minimumScaleFactor(0.8)
                }
            }
            .foregroundStyle(Ink.ink)
            .padding(.vertical, 8).padding(.horizontal, 4)
            .frame(maxWidth: .infinity, minHeight: g.shelf == .free ? 0 : 118, alignment: .top)
            .clay(radius: 16)
            .overlay(RoundedRectangle(cornerRadius: 20).stroke(on ? Ink.yellow : .clear, lineWidth: 4).padding(-4).padding(.bottom, 4))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(g.name + (open ? ". " + g.bio : ", locked. " + g.unlockHint))
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}
