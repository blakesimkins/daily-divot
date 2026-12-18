import Foundation
import DivotCore

/// One finished nine, kept on the phone for the menu's past rounds and best scores.
struct RoundRecord: Codable, Equatable, Identifiable {
    /// Course date, "2026-12-16".
    var date: String
    /// "daily" for the day's course, otherwise the world's id.
    var world: String
    /// The look the course was played in (for its picture).
    var theme: String
    var strokes: Int
    var par: Int
    var cards: [Int]
    var finished: Date
    /// Practice conditions other than standard (calm wind, soft greens...). Such rounds are kept
    /// in the list but never count as a best score. nil = standard (and every older round).
    var conditions: Conditions? = nil

    var id: String { "\(world)-\(date)-\(finished.timeIntervalSince1970)" }
    var toPar: Int { strokes - par }
    var isDaily: Bool { world == "daily" }
}

/// Finished rounds, newest first. Older rounds than the newest 200 are dropped.
struct RoundLog: Codable, Equatable {
    var rounds: [RoundRecord] = []

    mutating func add(_ r: RoundRecord) {
        rounds.insert(r, at: 0)
        if rounds.count > 200 { rounds.removeLast(rounds.count - 200) }
    }

    /// Lowest score to par, over every round or one world's ("daily" for the day's course).
    /// `nineOnly` leaves out 18-hole rounds (for "Best 9").
    func best(world: String? = nil, nineOnly: Bool = false) -> RoundRecord? {
        rounds.filter { (world == nil || $0.world == world) && ($0.conditions?.isStandard ?? true) && (!nineOnly || $0.cards.count <= 9) }
            .min { ($0.toPar, $0.finished) < ($1.toPar, $1.finished) }
    }

    /// Today's daily round, if it's been finished.
    func daily(on date: String) -> RoundRecord? {
        rounds.first { $0.isDaily && $0.date == date }
    }

    /// Average score to par over the latest `n` rounds.
    func average(last n: Int = 10) -> Double? {
        let r = rounds.prefix(n)
        guard !r.isEmpty else { return nil }
        return Double(r.reduce(0) { $0 + $1.toPar }) / Double(r.count)
    }

    /// Day numbers on which a round was finished (any course).
    var playedDays: Set<Int> { Set(rounds.map { CourseDate.dayNumber($0.date) }) }

    static func load() -> RoundLog {
        SavedData.load(RoundLog.self, "dd.rounds") ?? RoundLog()
    }

    func save() {
        if let d = try? JSONEncoder().encode(self) { UserDefaults.standard.set(d, forKey: "dd.rounds") }
    }

    /// "−3", "E", "+2".
    static func toParText(_ n: Int) -> String { n == 0 ? "E" : n < 0 ? "−\(-n)" : "+\(n)" }

    #if DEBUG
    static func sample() -> RoundLog {
        var log = RoundLog()
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"
        func date(_ ago: Int) -> String { f.string(from: Date().addingTimeInterval(Double(-ago) * 86400)) }
        for (ago, world, theme, strokes, par) in [(6, "daily", "links", 33, 31), (4, "lava", "lava", 28, 31), (3, "daily", "moon", 31, 31),
                                                  (2, "city", "city", 34, 32), (1, "daily", "cove", 34, 31)] {
            log.add(RoundRecord(date: date(ago), world: world, theme: theme, strokes: strokes, par: par,
                                cards: [], finished: Date().addingTimeInterval(Double(-ago) * 86400)))
        }
        return log
    }
    #endif
}

/// Loads saved JSON from UserDefaults without ever losing it.
///
/// `try? JSONDecoder().decode(...)` on its own turns "can't read this" into "nothing saved", and the
/// next save then writes the empty value over the player's real rounds, stats or badges. Here, data
/// that is there but won't decode (a field renamed or made non-optional in an update) is first copied
/// to "<key>.unreadable", so a later build can migrate it back. Only the first unreadable copy is kept.
enum SavedData {
    static func load<T: Decodable>(_ type: T.Type, _ key: String, defaults: UserDefaults = .standard) -> T? {
        guard let data = defaults.data(forKey: key) else { return nil }
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            let backup = key + ".unreadable"
            if defaults.data(forKey: backup) == nil { defaults.set(data, forKey: backup) }
            print("SavedData: couldn't read \(key) (kept a copy in \(backup)): \(error)")
            return nil
        }
    }
}
