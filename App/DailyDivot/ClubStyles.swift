import SwiftUI
import DivotCore

/// Club looks. Purely cosmetic: every style hits exactly the same, so the daily course stays a fair race.
enum ClubStyle: String, CaseIterable, Identifiable {
    case classic, gold, vintage, neon, midnight
    var id: String { rawValue }

    var name: String {
        switch self {
        case .classic: return "Classic"
        case .gold: return "Gold"
        case .vintage: return "Vintage"
        case .neon: return "Neon"
        case .midnight: return "Midnight"
        }
    }

    /// How to unlock it, shown while it's locked.
    var unlockHint: String {
        switch self {
        case .classic: return ""
        case .gold: return "Make a birdie"
        case .vintage: return "Finish 3 rounds"
        case .neon: return "Play 27 holes"
        case .midnight: return "Make an eagle"
        }
    }

    func unlocked(_ s: PlayerStats) -> Bool {
        switch self {
        case .classic: return true
        case .gold: return s.birdies >= 1
        case .vintage: return s.rounds >= 3
        case .neon: return s.holes >= 27
        case .midnight: return s.eagles >= 1
        }
    }

    /// Head gradient (top-left to bottom-right) for each club, and the shaft gradient.
    func head(_ club: ClubChoice) -> [String] {
        switch (self, club) {
        case (.classic, .driver): return ["#6f7cd8", "#2f3778", "#1b1f45"]
        case (.classic, _): return ["#ffffff", "#d4d8e4", "#9ea6ba", "#e3e6ee"]
        case (.gold, _): return ["#fff6c2", "#ffd23f", "#c8901a", "#ffe27a"]
        case (.vintage, .driver): return ["#e0a872", "#a0632b", "#5e3214"]
        case (.vintage, _): return ["#f6dcb6", "#c98d52", "#8a5a2b", "#e8b984"]
        case (.neon, .driver): return ["#ffb3d1", "#ff4f6e", "#8a2be2"]
        case (.neon, _): return ["#e6fff6", "#7be0c3", "#2fa38a", "#b8f5e2"]
        case (.midnight, _): return ["#8a86a3", "#3a3352", "#15111f", "#5d5876"]
        }
    }

    var shaft: [String] {
        switch self {
        case .classic, .gold: return ["#7d8497", "#f7f8fc", "#8d94a8"]
        case .vintage: return ["#9c7a52", "#f0dcc0", "#a3835c"]
        case .neon: return ["#1b1f2e", "#5a6178", "#1b1f2e"]
        case .midnight: return ["#15111f", "#4b4566", "#15111f"]
        }
    }

    /// Small details: the driver crown shine, the putter's aim line.
    var accent: String {
        switch self {
        case .classic: return "#ff4f6e"
        case .gold: return "#ff7a00"
        case .vintage: return "#2b2541"
        case .neon: return "#ffd23f"
        case .midnight: return "#ffd23f"
        }
    }
}

/// What the player has done, for unlocking club styles. Kept on the phone.
struct PlayerStats: Codable, Equatable {
    var holes = 0, rounds = 0, birdies = 0, eagles = 0
    // Daily streak: days in a row with today's course finished. Optional so older saved stats still load.
    var streakDays: Int?
    var bestStreak: Int?
    var lastStreakDay: Int?

    /// The streak as it stands today (it's still alive if the last finished course was yesterday).
    var streak: Int {
        guard let last = lastStreakDay, let n = streakDays else { return 0 }
        return CourseDate.dayNumber(CourseDate.today()) - last <= 1 ? n : 0
    }

    /// Call when today's course is finished. Returns true if this extended the streak.
    mutating func finishedDaily(_ date: String) -> Bool {
        let day = CourseDate.dayNumber(date)
        if lastStreakDay == day { return false }
        streakDays = lastStreakDay == day - 1 ? (streakDays ?? 0) + 1 : 1
        lastStreakDay = day
        bestStreak = max(bestStreak ?? 0, streakDays ?? 1)
        return true
    }

    static func load() -> PlayerStats {
        if let d = UserDefaults.standard.data(forKey: "dd.stats"), let v = try? JSONDecoder().decode(PlayerStats.self, from: d) { return v }
        return PlayerStats()
    }
    func save() {
        if let d = try? JSONEncoder().encode(self) { UserDefaults.standard.set(d, forKey: "dd.stats") }
    }
}

/// A club drawn side-on, head up, in a style (86 x 230, the shaft runs off the bottom).
/// The same drawing as the design board's club rack.
struct ClubArt: View {
    let club: ClubChoice
    let style: ClubStyle

    var body: some View {
        Canvas { ctx, size in
            ctx.scaleBy(x: size.width / 86, y: size.height / 230)
            let ink = Color(hex: "#2b2541")
            func grad(_ hexes: [String], _ a: CGPoint, _ b: CGPoint) -> GraphicsContext.Shading {
                .linearGradient(Gradient(colors: hexes.map { Color(hex: $0) }), startPoint: a, endPoint: b)
            }
            func shape(_ d: String, fill: GraphicsContext.Shading?, stroke: Color? = ink, width: CGFloat = 2.5) {
                let p = SVGPath.parse(d)
                if let fill { ctx.fill(p, with: fill) }
                if let stroke { ctx.stroke(p, with: .color(stroke), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round)) }
            }
            func line(_ d: String, _ c: Color, _ w: CGFloat, opacity: Double = 1) {
                ctx.stroke(SVGPath.parse(d), with: .color(c.opacity(opacity)), style: StrokeStyle(lineWidth: w, lineCap: .round, lineJoin: .round))
            }
            let head = style.head(club)
            // Shaft first; the head sits over its top.
            shape("M62,40 L66,236 L58,236 L55,40 Z", fill: grad(style.shaft, CGPoint(x: 55, y: 0), CGPoint(x: 66, y: 0)))
            switch club {
            case .driver:
                shape("M58,46 C58,36 52,24 40,20 C26,15 10,20 6,32 C3,42 6,52 16,56 C28,60 46,60 58,52 Z",
                      fill: grad(head, CGPoint(x: 6, y: 16), CGPoint(x: 30, y: 60)))
                line("M7,34 C6,42 8,50 15,54", Color.white.opacity(0.75), 3.5)
                line("M18,26 C28,21 40,22 48,28", Color(hex: style.accent), 2.5, opacity: 0.8)
                ctx.fill(Path(roundedRect: CGRect(x: 53, y: 40, width: 11, height: 12), cornerRadius: 2), with: .color(Color(hex: "#1f1b2e")))
            case .iron:
                shape("M60,58 L56,64 L12,56 C6,55 3,50 4,44 L8,20 C9,13 15,10 21,12 L58,30 Z",
                      fill: grad(head, CGPoint(x: 4, y: 10), CGPoint(x: 60, y: 64)))
                line("M14,24 L50,38 M12,32 L50,45 M10,40 L50,52", Color.black.opacity(0.28), 2)
                line("M12,17 L22,15", .white, 3)
                ctx.fill(Path(roundedRect: CGRect(x: 54, y: 30, width: 10, height: 16), cornerRadius: 2), with: .color(Color(hex: "#1f1b2e")))
            case .putter:
                shape("M4,22 C4,18 7,16 11,16 L52,16 C56,16 58,18 58,22 L58,32 C58,36 56,38 52,38 L11,38 C7,38 4,36 4,32 Z",
                      fill: grad(head, CGPoint(x: 4, y: 16), CGPoint(x: 58, y: 38)))
                line("M50,38 L50,46 C50,49 52,50 55,50 L60,50", ink, 7)
                line("M50,38 L50,46 C50,49 52,50 55,50 L60,50", Color(hex: style.shaft[1]), 3.5)
                line("M31,19 L31,35", Color(hex: style.accent), 3)
                line("M9,20 L48,20", .white, 2.5, opacity: 0.9)
            }
        }
        .accessibilityHidden(true)
    }
}

/// Just enough SVG path parsing for the club drawings: absolute M, L, C and Z.
enum SVGPath {
    static func parse(_ d: String) -> Path {
        var p = Path()
        var nums: [CGFloat] = [], cmd: Character = "M"
        func flush() {
            switch cmd {
            case "M": if nums.count >= 2 { p.move(to: CGPoint(x: nums[0], y: nums[1])) }
            case "L": if nums.count >= 2 { p.addLine(to: CGPoint(x: nums[0], y: nums[1])) }
            case "C": if nums.count >= 6 {
                p.addCurve(to: CGPoint(x: nums[4], y: nums[5]), control1: CGPoint(x: nums[0], y: nums[1]), control2: CGPoint(x: nums[2], y: nums[3]))
            }
            default: break
            }
            nums = []
        }
        var token = ""
        func endToken() { if let v = Double(token) { nums.append(CGFloat(v)) }; token = "" }
        for ch in d {
            if "MLCZ".contains(ch) {
                endToken(); flush(); cmd = ch
                if ch == "Z" { p.closeSubpath() }
            } else if ch == "," || ch == " " {
                endToken()
                // A command repeats when more numbers follow (e.g. several points after one L).
                if (cmd == "L" || cmd == "M") && nums.count == 2 { flush() }
                if cmd == "C" && nums.count == 6 { flush() }
            } else {
                token.append(ch)
            }
        }
        endToken(); flush()
        return p
    }
}
