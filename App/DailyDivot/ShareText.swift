import Foundation
import DivotCore

/// The Wordle-style text for sharing a finished daily round: one coloured square per hole.
enum ShareText {
    /// 🟪 eagle or better · 🟩 birdie · ⬜️ par · 🟨 bogey · 🟥 double bogey or worse. A hole in one gets a ⛳️.
    static func square(_ strokes: Int, par: Int) -> String {
        if strokes == 1 { return "⛳️" }
        switch strokes - par {
        case ...(-2): return "🟪"
        case -1: return "🟩"
        case 0: return "⬜️"
        case 1: return "🟨"
        default: return "🟥"
        }
    }

    /// Course number counted from the first daily course (2026-12-14 is #1).
    static func number(_ date: String) -> Int { CourseDate.dayNumber(date) - CourseDate.dayNumber("2026-12-14") + 1 }

    @MainActor static func round(date: String, course: String, cards: [Int], pars: [Int], streak: Int, link: URL?) -> String {
        let total = cards.reduce(0, +), toPar = total - pars.prefix(cards.count).reduce(0, +)
        let squares = zip(cards, pars).map { square($0, par: $1) }
        var lines = [
            "Dimple #\(number(date)) · \(course)",
            "\(Game.fmtPar(toPar)) (\(total))",
            "",
            squares.prefix(3).joined() + " " + squares.dropFirst(3).prefix(3).joined() + " " + squares.dropFirst(6).joined(),
        ]
        if streak > 1 { lines.append("🔥 \(streak)-day streak") }
        if let link { lines += ["", "Play me: \(link.absoluteString)"] }
        return lines.joined(separator: "\n")
    }
}
