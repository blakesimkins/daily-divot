import Foundation

/// Course days are plain "YYYY-MM-DD" strings in the player's local calendar.
public enum CourseDate {
    /// Day number since the launch date (2026-12-01 is day 1).
    public static func dayNumber(_ s: String) -> Int {
        let p = s.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return 0 }
        return daysFromCivil(p[0], p[1], p[2]) - daysFromCivil(2026, 12, 1) + 1
    }

    /// The calendar course days are counted in: always Gregorian, in the device's time zone.
    /// `Calendar.current` can be Buddhist, Japanese, Hebrew, Islamic and so on, whose years and
    /// months would name a different (wrong) course.
    public static var calendar: Calendar { gregorian(in: .current) }

    static func gregorian(in zone: TimeZone) -> Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = zone
        return c
    }

    /// Today's date string in the device's time zone.
    /// Only the passed calendar's time zone is used: the date is always Gregorian.
    public static func today(_ now: Date = Date(), calendar: Calendar = .current) -> String {
        let c = gregorian(in: calendar.timeZone).dateComponents([.year, .month, .day], from: now)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 1, c.day ?? 1)
    }

    /// Local midnight at the start of a "YYYY-MM-DD" course day, or nil if the string isn't one.
    public static func date(_ s: String, in zone: TimeZone = .current) -> Date? {
        let p = s.split(separator: "-", omittingEmptySubsequences: false)
        guard p.count == 3, p[0].count == 4, p[1].count == 2, p[2].count == 2,
              let y = Int(p[0]), let m = Int(p[1]), let d = Int(p[2]), (1...12).contains(m), (1...31).contains(d) else { return nil }
        let cal = gregorian(in: zone)
        guard let date = cal.date(from: DateComponents(year: y, month: m, day: d)) else { return nil }
        let back = cal.dateComponents([.year, .month, .day], from: date)
        return back.year == y && back.month == m && back.day == d ? date : nil   // rejects "2026-02-30"
    }

    // Howard Hinnant's days-from-civil algorithm (proleptic Gregorian).
    static func daysFromCivil(_ y0: Int, _ m: Int, _ d: Int) -> Int {
        let y = m <= 2 ? y0 - 1 : y0
        let era = (y >= 0 ? y : y - 399) / 400
        let yoe = y - era * 400
        let doy = (153 * (m + (m > 2 ? -3 : 9)) + 2) / 5 + d - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        return era * 146_097 + doe - 719_468
    }
}
