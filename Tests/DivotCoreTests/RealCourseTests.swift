import XCTest
@testable import DivotCore

final class RealCourseTests: XCTestCase {
    func testRealCoursesArePlayable() {
        XCTAssertGreaterThanOrEqual(RealCourses.all.count, 4)
        for base in RealCourses.all {
            // Every hole the course has: all 18 where it has them.
            let rc = base.playing(.all)
            let course = Course(real: rc, date: "2026-12-17")
            XCTAssertEqual(course.pars.count, rc.hasEighteen ? 18 : 9, rc.id)
            for i in 0..<course.pars.count {
                let h = course.hole(i)
                // Aerial-photo cover is there and mostly known.
                let cv = try! XCTUnwrap(h.cover, "\(rc.id) \(i + 1): no cover")
                // (On the coast "none" is the open sea.)
                if rc.theme != "coast" {
                    XCTAssertLessThan(Double(cv.kinds.filter { $0 == .none }.count) / Double(cv.kinds.count), 0.05, "\(rc.id) \(i + 1)")
                }
                // The tee and the cup are on dry ground, and the hole is a sensible Dimple length.
                XCTAssertEqual(h.surface(0, 0) == h.theme.green, false, "\(rc.id) \(i + 1)")
                XCTAssertFalse(h.ponds.contains { hypot($0.x, $0.z) < $0.r + 4 }, "\(rc.id) \(i + 1): pond on the tee")
                XCTAssertFalse(h.ponds.contains { hypot($0.x - h.cup.x, $0.z - h.cup.z) < h.greenRadius + $0.r }, "\(rc.id) \(i + 1): pond on the green")
                let range: ClosedRange<Double> = h.par == 3 ? 70...200 : (h.par == 4 ? 180...400 : 280...480)
                XCTAssertTrue(range.contains(h.length), "\(rc.id) \(i + 1): par \(h.par) is \(Int(h.length)) yards")
            }
            for seed in [7, 21] as [UInt32] {
                let (scores, _) = RoundTests.playRound(course, seed: seed)
                XCTAssertTrue(scores.allSatisfy { (1...HolePlay.maxStrokes).contains($0) })
                let total = scores.reduce(0, +)
                print("\(rc.id): \(scores) = \(total) (par \(course.totalPar))")
            }
        }
    }

    func testSameLayoutEveryDayWindChanges() {
        let rc = RealCourses.all[0]
        let a = Course(real: rc, date: "2026-12-17"), b = Course(real: rc, date: "2026-12-18")
        XCTAssertEqual(a.hole(2).cup, b.hole(2).cup)
        XCTAssertEqual(a.hole(2).bunkers.count, b.hole(2).bunkers.count)
        XCTAssertEqual(a.hole(2).cylinders.count, b.hole(2).cylinders.count)
        XCTAssertNotEqual(a.hole(2).wind.x, b.hole(2).wind.x)
    }

    func testNinesAndWorldIDs() {
        let gm = try! XCTUnwrap(RealCourses.byID("goldmill"))
        XCTAssertTrue(gm.hasEighteen)
        XCTAssertEqual(gm.nine, .front)
        XCTAssertEqual(gm.holes.map(\.number), Array(1...9))
        XCTAssertEqual(gm.worldID, "goldmill")
        let back = try! XCTUnwrap(RealCourses.byID("goldmill:back"))
        XCTAssertEqual(back.holes.map(\.number), Array(10...18))
        XCTAssertEqual(back.worldID, "goldmill:back")
        XCTAssertEqual(RealCourses.byID("goldmill:all")?.holes.count, 18)
        XCTAssertNil(RealCourses.byID("goldmill:middle"))
        // Courses known for their back nine still open there.
        XCTAssertEqual(RealCourses.byID("pebblebreach")?.holes.first?.number, 10)
        XCTAssertEqual(RealCourses.byID("pebblebreach:front")?.worldID, "pebblebreach:front")
        // Nine-hole courses ignore the choice.
        let pixie = try! XCTUnwrap(RealCourses.byID("pixieredhills:all"))
        XCTAssertEqual(pixie.holes.count, 9)
        XCTAssertFalse(pixie.hasEighteen)
        // A hole is the same in any nine, and hole numbers follow the real course.
        let c9 = Course(real: back, date: "2026-12-18"), c18 = Course(real: gm.playing(.all), date: "2026-12-18")
        XCTAssertEqual(c9.number(0), 10)
        // The scorecard asks for hole cards.count - 1, which is -1 before any hole is scored: no crash.
        XCTAssertEqual(c9.number(-1), 0)
        XCTAssertEqual(c9.number(99), 100)
        XCTAssertEqual(c9.hole(2).cup, c18.hole(11).cup)
        XCTAssertEqual(c9.hole(2).wind.x, c18.hole(11).wind.x)
        XCTAssertEqual(RealCourses.baseID("goldmill:all"), "goldmill")
        // Every hole knows where it sits on its course, for the real surroundings.
        for rc in RealCourses.all { for h in rc.playing(.all).holes { XCTAssertNotNil(h.placement, "\(rc.id) \(h.number)") } }
        // The tee is the hole's origin, at the tee's own height.
        let p = try! XCTUnwrap(gm.holes[0].placement)
        let t = p.game(p.teeX, p.teeZ, metres: p.teeMetres)
        XCTAssertEqual(t.x, 0, accuracy: 1e-9); XCTAssertEqual(t.y, 0, accuracy: 1e-9); XCTAssertEqual(t.z, 0, accuracy: 1e-9)
    }

    func testDailyRotationUnchanged() {
        // The real-course looks must never join the daily rotation.
        XCTAssertEqual(Themes.all.count, 8)
        XCTAssertNotNil(Themes.byID("wasatch"))
        XCTAssertNotNil(Themes.byID("redrock"))
        XCTAssertNotNil(Themes.byID("coast"))
        XCTAssertNotNil(Themes.byID("lowcountry"))
    }
}
