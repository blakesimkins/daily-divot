import Foundation
import XCTest
@testable import DivotCore

/// Checks the Swift port against data produced by the web game (tools/make-fixtures.js).
final class GoldenTests: XCTestCase {
    struct Golden: Decodable {
        let hashes: [String: UInt32]
        let rng: [Double]
        let days: [String: Day]
        let courses: [GCourse]
        struct Day: Decodable { let n: Int; let theme: String }
        struct GCourse: Decodable { let date: String; let theme: String; let pars: [Int]; let holes: [GHole] }
        struct GHole: Decodable {
            let par: Int; let len: Double; let path: [[Double]]
            let cup: P3; let tee: PY; let wind: PXZ
            let counts: [String: Int]
            let boxes: [[Value]]; let cyls: [[Value]]
            let samples: [Sample]; let shots: [GShot]
        }
        struct P3: Decodable { let x: Double; let y: Double; let z: Double }
        struct PY: Decodable { let y: Double }
        struct PXZ: Decodable { let x: Double; let z: Double }
        struct Sample: Decodable { let x: Double; let z: Double; let h: Double; let s: String?; let top: Double? }
        struct GShot: Decodable { let club: Int; let p: Double; let yaw: Double; let sd: Int?; let ss: Int?; let result: String; let steps: Int; let x: Double; let y: Double; let z: Double; let lie: String }
        enum Value: Decodable {
            case n(Double), s(String)
            init(from d: Decoder) throws {
                let c = try d.singleValueContainer()
                if let v = try? c.decode(Double.self) { self = .n(v) } else { self = .s(try c.decode(String.self)) }
            }
            var num: Double { if case .n(let v) = self { return v }; return .nan }
            var str: String { if case .s(let v) = self { return v }; return "" }
        }
    }

    static let golden: Golden = {
        let url = Bundle.module.url(forResource: "golden", withExtension: "json", subdirectory: "Fixtures")!
        return try! JSONDecoder().decode(Golden.self, from: Data(contentsOf: url))
    }()

    func close(_ a: Double, _ b: Double, _ tol: Double = 2e-6, _ msg: @autoclosure () -> String = "") {
        XCTAssertLessThanOrEqual(abs(a - b), tol, msg())
    }

    func testHashAndRandom() {
        for (s, h) in Self.golden.hashes { XCTAssertEqual(divotHash(s), h, s) }
        var r = SeededRandom(seed: Int32(12345))
        for i in 0..<8 { XCTAssertEqual(r.next(), Self.golden.rng[i]) }
        var r2 = SeededRandom(seed: Int32(-123456789))
        for i in 0..<4 { XCTAssertEqual(r2.next(), Self.golden.rng[8 + i]) }
    }

    func testDaysAndThemes() {
        for (d, v) in Self.golden.days {
            XCTAssertEqual(CourseDate.dayNumber(d), v.n, d)
            XCTAssertEqual(Themes.forDate(d).id, v.theme, d)
        }
    }

    func testCourseLayouts() {
        for gc in Self.golden.courses {
            let course = Course(date: gc.date)
            XCTAssertEqual(course.theme.id, gc.theme)
            XCTAssertEqual(course.pars, gc.pars)
            for (i, gh) in gc.holes.enumerated() {
                let h = course.hole(i), tag = "\(gc.date) \(gc.theme) hole \(i + 1)"
                XCTAssertEqual(h.par, gh.par, tag)
                close(h.length, gh.len, 2e-6, tag + " length")
                XCTAssertEqual(h.path.count, gh.path.count, tag)
                close(h.cup.x, gh.cup.x, 2e-6, tag + " cup x"); close(h.cup.y, gh.cup.y, 2e-6, tag + " cup y"); close(h.cup.z, gh.cup.z, 2e-6, tag + " cup z")
                close(h.tee.y, gh.tee.y, 2e-6, tag + " tee y")
                close(h.wind.x, gh.wind.x, 2e-6, tag + " wind"); close(h.wind.z, gh.wind.z, 2e-6, tag + " wind")
                XCTAssertEqual(h.boxes.count, gh.counts["boxes"], tag + " boxes")
                XCTAssertEqual(h.cylinders.count, gh.counts["cyls"], tag + " cyls")
                XCTAssertEqual(h.bunkers.count, gh.counts["bunkers"], tag + " bunkers")
                XCTAssertEqual(h.ponds.count, gh.counts["ponds"], tag + " ponds")
                XCTAssertEqual(h.bands.count, gh.counts["bands"], tag + " bands")
                XCTAssertEqual(h.craters.count, gh.counts["craters"], tag + " craters")
                XCTAssertEqual(h.decor.count, gh.counts["decor"], tag + " decor")
                for (b, g) in zip(h.boxes, gh.boxes) {
                    close(b.x, g[0].num, 2e-6, tag + " box"); close(b.y, g[1].num, 2e-6, tag + " box"); close(b.z, g[2].num, 2e-6, tag + " box")
                    close(b.yaw, g[6].num, 2e-6, tag + " box yaw"); XCTAssertEqual(b.surface.rawValue, g[7].str, tag)
                }
                for (c, g) in zip(h.cylinders, gh.cyls) {
                    close(c.x, g[0].num, 2e-6, tag + " cyl"); close(c.z, g[1].num, 2e-6, tag + " cyl"); close(c.y1, g[4].num, 2e-6, tag + " cyl")
                }
                for s in gh.samples {
                    close(h.height(s.x, s.z), s.h, 2e-6, tag + " height")
                    if h.theme.kind == .terrain { XCTAssertEqual(h.surface(s.x, s.z).rawValue, s.s, tag + " surface") }
                    if let t = s.top { close(h.top(s.x, s.z) ?? .nan, t, 2e-6, tag + " top") } else { XCTAssertNil(h.top(s.x, s.z), tag) }
                }
            }
        }
    }

    /// Full shots from each tee. Physics is chaotic, so this is the strictest check of the port.
    func testShots() {
        var exact = 0, total = 0
        for gc in Self.golden.courses {
            let course = Course(date: gc.date)
            for (i, gh) in gc.holes.enumerated() {
                let h = course.hole(i)
                for gs in gh.shots {
                    var b = Ball(at: Vec3(h.tee.x, h.tee.y + Ball.radius, h.tee.z))
                    Shots.settle(h, &b)
                    Shots.strike(h, &b, club: Club(rawValue: gs.club)!, power: gs.p, yaw: gs.yaw)
                    var res: ShotOutcome?, n = 0
                    while res == nil && n < 240 * 40 {
                        if let sd = gs.sd, n == gs.ss { Physics.swipe(h, &b, club: Club(rawValue: gs.club)!, dir: sd) }
                        res = Physics.step(h, &b); n += 1
                    }
                    let tag = "\(gc.theme) hole \(i + 1) club \(gs.club)"
                    total += 1
                    XCTAssertEqual(res?.rawValue, gs.result, tag)
                    let d = hyp(b.position.x - gs.x, b.position.z - gs.z)
                    XCTAssertEqual(n, gs.steps, tag + " step count")
                    XCTAssertLessThan(d, 1e-9, tag + " landed \(d) yds from the web result")
                    XCTAssertEqual(b.lie.rawValue, gs.lie, tag)
                    if n == gs.steps && d < 1e-9 { exact += 1 }
                }
            }
        }
        XCTAssertEqual(exact, total)
        print("Shots matching the web game exactly: \(exact)/\(total)")
    }
}
