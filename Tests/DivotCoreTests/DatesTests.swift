import XCTest
@testable import DivotCore

final class DatesTests: XCTestCase {
    /// Every player gets the same course day, whatever calendar their phone is set to.
    func testTodayIsGregorianOnEveryCalendar() {
        let noon = ISO8601DateFormatter().date(from: "2026-12-18T12:00:00Z")!
        for id: Calendar.Identifier in [.gregorian, .buddhist, .japanese, .hebrew, .islamicUmmAlQura, .persian, .chinese] {
            var cal = Calendar(identifier: id)
            cal.timeZone = TimeZone(identifier: "UTC")!
            XCTAssertEqual(CourseDate.today(noon, calendar: cal), "2026-12-18", "\(id)")
        }
    }

    /// The passed calendar's time zone still decides which local day it is.
    func testTodayUsesTheTimeZone() {
        let late = ISO8601DateFormatter().date(from: "2026-12-18T23:30:00Z")!
        var tokyo = Calendar(identifier: .japanese)
        tokyo.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        XCTAssertEqual(CourseDate.today(late, calendar: tokyo), "2026-12-19")
        var la = Calendar(identifier: .buddhist)
        la.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        XCTAssertEqual(CourseDate.today(late, calendar: la), "2026-12-18")
    }

    func testParsingCourseDays() {
        let utc = TimeZone(identifier: "UTC")!
        XCTAssertEqual(CourseDate.date("2026-12-18", in: utc), ISO8601DateFormatter().date(from: "2026-12-18T00:00:00Z"))
        for bad in ["", "2026-12-1", "2026-12-018", "2026-12-18 ", "2026-02-30", "2026-13-01", "26-12-18", "2026/12/18"] {
            XCTAssertNil(CourseDate.date(bad, in: utc), bad)
        }
        XCTAssertNotNil(CourseDate.date("2028-02-29", in: utc))
    }
}
