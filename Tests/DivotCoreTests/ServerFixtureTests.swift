import XCTest
@testable import DivotCore

/// Bot rounds on real daily courses, shared with the leaderboard server (server/test) so its
/// JavaScript replay check is proven to give the same scores as the app.
/// Regenerate after a rules or physics change: DIVOT_WRITE_ROUNDS=1 swift test --filter ServerFixtureTests
final class ServerFixtureTests: XCTestCase {
    struct Round: Codable { var date: String; var scores: [Int]; var shots: [[[Double]]] }

    static let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/rounds.json")

    func makeRounds() -> [Round] {
        let dates = ["2026-12-14", "2026-12-15", "2026-12-16", "2026-12-17", "2026-12-18", "2026-12-19", "2026-12-20", "2026-12-21"]
        return dates.enumerated().map { k, date in
            let course = Course(date: date)
            let (scores, shots) = RoundTests.playRound(course, seed: UInt32(500 + k))
            return Round(date: date, scores: scores, shots: shots.map { $0.map { [Double($0.club.rawValue), $0.power, $0.yaw] } })
        }
    }

    func testRoundFixturesStillReplay() throws {
        if ProcessInfo.processInfo.environment["DIVOT_WRITE_ROUNDS"] != nil {
            let enc = JSONEncoder()
            enc.outputFormatting = [.sortedKeys]
            try enc.encode(makeRounds()).write(to: Self.url)
        }
        let rounds = try JSONDecoder().decode([Round].self, from: Data(contentsOf: Self.url))
        XCTAssertEqual(rounds.count, 8)
        for r in rounds {
            let course = Course(date: r.date)
            for i in 0..<9 {
                let inputs = r.shots[i].map { ShotInput(club: Club(rawValue: Int($0[0]))!, power: $0[1], yaw: $0[2]) }
                XCTAssertEqual(Replay.score(course.hole(i), shots: inputs), r.scores[i], "\(r.date) hole \(i + 1)")
            }
        }
    }
}
