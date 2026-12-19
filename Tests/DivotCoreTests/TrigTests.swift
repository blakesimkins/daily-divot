import Foundation
import XCTest
@testable import DivotCore

/// The portable sin, cos and atan2 must give exactly the bits pinned in Fixtures/trig.json (tools/make-trig-fixtures.js),
/// which the web game and the server's port give too. Run this on every platform the game ships on.
final class TrigTests: XCTestCase {
    struct Fixture: Decodable { let trig: [[String]]; let atan2: [[String]] }

    func testMatchesPinnedBits() throws {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "trig", withExtension: "json", subdirectory: "Fixtures"))
        let f = try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url))
        func d(_ s: String) -> Double { Double(bitPattern: UInt64(s, radix: 16)!) }
        func same(_ a: Double, _ b: Double) -> Bool { a.bitPattern == b.bitPattern || (a.isNaN && b.isNaN) }
        var bad = 0
        for t in f.trig {
            let x = d(t[0])
            if !same(Trig.sin(x), d(t[1])) { bad += 1; if bad < 10 { XCTFail("sin(\(x)) = \(Trig.sin(x)), want \(d(t[1]))") } }
            if !same(Trig.cos(x), d(t[2])) { bad += 1; if bad < 10 { XCTFail("cos(\(x)) = \(Trig.cos(x)), want \(d(t[2]))") } }
        }
        for t in f.atan2 {
            let y = d(t[0]), x = d(t[1])
            if !same(Trig.atan2(y, x), d(t[2])) { bad += 1; if bad < 10 { XCTFail("atan2(\(y), \(x)) = \(Trig.atan2(y, x)), want \(d(t[2]))") } }
        }
        XCTAssertEqual(bad, 0)
        XCTAssertGreaterThan(f.trig.count + f.atan2.count, 2500)
    }
}
