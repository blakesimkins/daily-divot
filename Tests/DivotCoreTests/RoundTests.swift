import XCTest
@testable import DivotCore

final class RoundTests: XCTestCase {
    /// A simple bot that aims where the game suggests, with a little human error.
    static func playRound(_ course: Course, seed: UInt32) -> (scores: [Int], shots: [[ShotInput]]) {
        var r = SeededRandom(seed: seed)
        var scores: [Int] = [], all: [[ShotInput]] = []
        for i in 0..<9 {
            var play = HolePlay(hole: course.hole(i))
            var inputs: [ShotInput] = []
            while !play.finished {
                let club = Shots.suggestedClub(play.hole, play.ball)
                let d = Double(play.yardsToPin)
                var power = 1.0
                for p in stride(from: 0.05, through: 1.0, by: 0.01) {
                    if Double(Shots.estimate(play.hole, play.ball, club: club, power: p).yards) >= d { power = p; break }
                }
                power = clamp(power * (1 + (r.next() - 0.5) * 0.12), 0.05, 1)
                let yaw = Shots.suggestedYaw(play.hole, play.ball) + (r.next() - 0.5) * 0.09
                let s = ShotInput(club: club, power: power, yaw: yaw)
                inputs.append(s)
                play.play(club: s.club, power: s.power, yaw: s.yaw)
            }
            scores.append(play.strokes)
            all.append(inputs)
        }
        return (scores, all)
    }

    func testEveryWorldIsPlayable() {
        for (k, theme) in Themes.all.enumerated() {
            let course = Course(date: "2026-12-14", seed: UInt32(1000 + k), theme: theme)
            let (scores, _) = Self.playRound(course, seed: 7)
            let total = scores.reduce(0, +)
            XCTAssertEqual(scores.count, 9)
            XCTAssertTrue(scores.allSatisfy { (1...HolePlay.maxStrokes).contains($0) })
            print("\(theme.id): \(total) (par \(course.totalPar), \(total - course.totalPar >= 0 ? "+" : "")\(total - course.totalPar))")
        }
    }

    /// The server-side check: replaying recorded inputs must give the same score.
    func testReplayReproducesScore() {
        let course = Course(date: "2026-12-14")
        let (scores, shots) = Self.playRound(course, seed: 99)
        for i in 0..<9 {
            XCTAssertEqual(Replay.score(course.hole(i), shots: shots[i]), scores[i], "hole \(i + 1)")
        }
        // A tampered round (one shot removed) must not verify as the same score.
        if let i = shots.firstIndex(where: { $0.count > 1 }) {
            XCTAssertNotEqual(Replay.score(course.hole(i), shots: Array(shots[i].dropLast())), scores[i])
        }
    }

    func testCourseIsStableAndCached() {
        let a = Course(date: "2027-02-01"), b = Course(date: "2027-02-01")
        XCTAssertEqual(a.pars, b.pars)
        XCTAssertEqual(a.totalPar, 36)
        XCTAssertTrue(a.hole(0) === a.hole(0))
        XCTAssertEqual(a.hole(4).cup, b.hole(4).cup)
    }
}
