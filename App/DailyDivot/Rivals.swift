import Foundation
import DivotCore

/// A friend's ball on a challenge hole they've already played. Their shots are replayed with the same
/// physics, one at a time, between yours: after each of your shots you watch their next one fly,
/// so it feels like playing the hole together even though nobody has to wait for anybody.
struct Rival {
    let id: String
    let name: String
    /// Ball colour (hex), so each friend's ball is easy to tell apart from yours.
    let color: String
    let shots: [ShotInput]
    let strokes: Int
    /// Has the honors over you on this hole: their shot comes before yours (on the tee and after).
    let first: Bool
    var play: HolePlay
    /// Shots started so far.
    var hit = 0
    var flying = false
    /// Hidden on the tee until they hit, so it doesn't sit on top of yours.
    var visible = false
    var holed = false
    var draw: Vec3
    var yaw = 0.0

    var done: Bool { hit >= shots.count && !flying }

    static let colors = ["#ff5a5f", "#3a86ff", "#ffbe0b", "#8338ec", "#06d6a0", "#ff8fab"]

    init(id: String, name: String, color: String, shots: [ShotInput], strokes: Int, first: Bool, hole: Hole) {
        self.id = id
        self.name = name
        self.color = color
        self.shots = shots
        self.strokes = strokes
        self.first = first
        play = HolePlay(hole: hole)
        draw = play.ball.position
    }

    /// First name only, for labels.
    var shortName: String { String(name.split(separator: " ").first ?? Substring(name)) }

    /// Start their next shot.
    mutating func strike() {
        let s = shots[hit]
        play.strike(club: s.club, power: s.power, yaw: s.yaw)
        hit += 1
        flying = true
        visible = true
        yaw = s.yaw
    }

    /// Run their shot in flight on by up to `steps` physics steps (swiping spin when they did).
    /// Returns true when the shot has ended and the rules (drops, tap-ins) are applied.
    mutating func advance(steps: Int) -> Bool {
        for _ in 0..<steps {
            if let sw = shots[hit - 1].swipe, sw.step == play.shotSteps { play.swipe(dir: sw.dir) }
            let out = play.advance(steps: 1) ?? (play.shotSteps > 240 * 40 ? .rest : nil)
            if let out {
                let ev = play.finish(out)
                flying = false
                holed = ev.outcome == .holed
                draw = play.ball.position
                return true
            }
        }
        draw = play.ball.position
        return false
    }

    /// Play their next shot instantly (catching up, or skipping the replay).
    mutating func playInstantly() {
        if !flying { strike() }
        while !advance(steps: 2000) {}
    }

    /// Who tees off first on a hole: lowest score on the hole before, ties keep the order they had
    /// (the golf rule). Hole 1 goes in seat order, challenger first. Holes not played yet don't move anyone.
    static func honors(_ players: [(id: String, cards: [Int?])], hole: Int) -> [String] {
        var order = Array(players.indices)
        for h in 0..<min(hole, 9) {
            let score = { (i: Int) -> Int in
                let c = players[i].cards
                return h < c.count ? (c[h] ?? 99) : 99
            }
            order = order.enumerated().sorted { a, b in
                let sa = score(a.element), sb = score(b.element)
                return sa != sb ? sa < sb : a.offset < b.offset
            }.map(\.element)
        }
        return order.map { players[$0].id }
    }
}
