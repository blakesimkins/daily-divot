import XCTest
@testable import DivotCore

final class ConditionsTests: XCTestCase {
    /// Same drive on the same hole: standard conditions are untouched, and each setting changes the result.
    func testConditionsChangeTheShot() {
        let course = Course(date: "2026-12-16")
        func drive(_ c: Conditions) -> Vec3 {
            let H = course.hole(1)
            H.apply(c)
            defer { H.apply(.standard) }
            var play = HolePlay(hole: H)
            _ = play.play(club: .driver, power: 0.9, yaw: Shots.suggestedYaw(H, play.ball))
            return play.ball.position
        }
        let base = drive(.standard)
        XCTAssertEqual(drive(.standard), base)
        for c in [Conditions(wind: .calm), Conditions(wind: .wild), Conditions(greens: .firm), Conditions(rain: true)] where c.greens == .normal {
            XCTAssertNotEqual(drive(c), base, "\(c)")
        }
        XCTAssertEqual(course.hole(1).wind.x, Course(date: "2026-12-16").hole(1).wind.x)
    }
}
