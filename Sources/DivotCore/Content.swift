// Surfaces, clubs and worlds. Values match the web game.

public enum Surface: String, Codable, Sendable, CaseIterable {
    case fair, rough, sand, green, wood, bounce, ice, snow, roof, turf, carpet, counter
    case rock, ash, moon, dust, metal, rug, floor, oob

    /// Restitution (bounciness) and rolling friction.
    public var bounce: Double { Surface.table[self]!.e }
    public var friction: Double { Surface.table[self]!.mu }

    /// Lies that cut full-swing distance (rough-like). Sand and dust are handled separately.
    public var roughFactor: Double? {
        switch self {
        case .rough: return 0.9
        case .snow: return 0.88
        case .oob: return 0.8
        case .sand, .dust: return 0.65
        default: return nil
        }
    }

    /// Rough under the softer roll-out rules (`Hole.spinRules`): it grabs the ball. Same as core.js `ROUGH2`.
    static let softRough: [Surface: (e: Double, mu: Double)] = [.rough: (0.12, 2.2), .oob: (0.12, 2.4)]

    static let table: [Surface: (e: Double, mu: Double)] = [
        .fair: (0.25, 0.62), .rough: (0.2, 1.3), .sand: (0.04, 4), .green: (0.25, 0.2),
        .wood: (0.42, 0.5), .bounce: (0.72, 0.4), .ice: (0.3, 0.08), .snow: (0.08, 1.9),
        .roof: (0.36, 0.55), .turf: (0.25, 0.22), .carpet: (0.2, 0.55), .counter: (0.4, 0.22),
        .rock: (0.45, 0.6), .ash: (0.28, 0.55), .moon: (0.3, 0.65), .dust: (0.05, 3),
        .metal: (0.5, 0.4), .rug: (0.22, 0.22), .floor: (0.4, 0.5), .oob: (0.2, 1.5),
    ]
}

public enum Club: Int, CaseIterable, Codable, Sendable {
    case driver = 0, iron, wedge, putter

    public var name: String { ["Driver", "Iron", "Wedge", "Putter"][rawValue] }
    /// Launch speed at full power, in yards per second, at normal gravity.
    public var speed: Double { [84, 56, 41, 26][rawValue] }
    /// Launch angle in degrees.
    public var loft: Double { [18, 33, 50, 0][rawValue] }
    /// Backspin that bleeds speed on the first hard bounces.
    public var spin: Double { [0.08, 0.3, 0.6, 0][rawValue] }
    /// Natural spin under the softer roll-out rules (`Hole.spinRules`): drives run about a third less,
    /// irons land softer. Same as core.js `SPIN2`.
    public var softSpin: Double { [0.27, 0.4, 0.6, 0][rawValue] }
    /// How hard a full mid-air swipe works for this club (the putter gets none). Same as core.js `SWIPE`.
    public var swipeStrength: Double { [24, 8, 3, 0][rawValue] }
    public var carryLabel: String { ["~180", "~130", "~75", "roll"][rawValue] }
    /// Carry the aim helper plans for.
    var planCarry: Double { [175, 125, 70, 40][rawValue] }
}

public let normalGravity: Double = 22

public enum WorldKind: String, Codable, Sendable { case terrain, platform }
public enum BandKind: String, Codable, Sendable { case void, lava, water }
public enum PropSet: String, Codable, Sendable { case tree, roof, furniture, kitchen, pine, rocks, moon, cove }

public struct Theme: Sendable {
    public let id: String
    public let name: String
    public let blurb: String
    public let kind: WorldKind
    /// Hill amplitude for terrain worlds.
    public let amplitude: Double
    public let fairwayWidth: Double
    public let fair: Surface, rough: Surface, bunker: Surface?, green: Surface, oob: Surface
    public let gravity: Double
    public let wind: Double
    public let sea: Double?
    public let floorY: Double?
    public let props: PropSet
    // Terrain features: [min, max] counts.
    let ponds: ClosedRange<Int>?
    let bunkers: ClosedRange<Int>?
    let craters: ClosedRange<Int>?
    let bands: (kind: BandKind, count: ClosedRange<Int>, width: ClosedRange<Double>)?
    // Platform layout.
    let gap: ClosedRange<Double>
    let segment: ClosedRange<Double>
    let step: Double
    // Look.
    public let skyTop: String, skyBottom: String, farColor: String, flagColor: String, bandColor: String
    public let floorColor: String?
}

public enum Themes {
    public static let all: [Theme] = [
        Theme(id: "links", name: "Pinecrest Links", blurb: "A proper course. Ponds, bunkers and a breeze off the hills.",
              kind: .terrain, amplitude: 2.6, fairwayWidth: 13, fair: .fair, rough: .rough, bunker: .sand, green: .green, oob: .oob,
              gravity: normalGravity, wind: 1, sea: nil, floorY: nil, props: .tree,
              ponds: 1...2, bunkers: 3...6, craters: nil, bands: nil, gap: 0...0, segment: 0...0, step: 0,
              skyTop: "#5cc2ff", skyBottom: "#dff6ff", farColor: "#7cc98a", flagColor: "#ff4d4d", bandColor: "#3fa34d", floorColor: nil),
        Theme(id: "city", name: "Downtown Rooftops", blurb: "Hop the gaps between skyscrapers. Miss, and it is a long way down.",
              kind: .platform, amplitude: 0, fairwayWidth: 14, fair: .roof, rough: .roof, bunker: nil, green: .turf, oob: .roof,
              gravity: normalGravity, wind: 1.4, sea: nil, floorY: -70, props: .roof,
              ponds: nil, bunkers: nil, craters: nil, bands: nil, gap: 12...26, segment: 45...90, step: 7,
              skyTop: "#ff8f6b", skyBottom: "#ffe0a6", farColor: "#7a5a8f", flagColor: "#2ec4b6", bandColor: "#f06a4f", floorColor: "#3b3550"),
        Theme(id: "house", name: "The Living Room", blurb: "You are tiny. Carpet rough, couch cushions that launch you, and a coffee table to sneak under.",
              kind: .terrain, amplitude: 0, fairwayWidth: 12, fair: .carpet, rough: .floor, bunker: nil, green: .rug, oob: .floor,
              gravity: normalGravity, wind: 0, sea: nil, floorY: nil, props: .furniture,
              ponds: nil, bunkers: nil, craters: nil, bands: nil, gap: 0...0, segment: 0...0, step: 0,
              skyTop: "#ffe2a6", skyBottom: "#ffd27e", farColor: "#f3c46b", flagColor: "#7a4dff", bandColor: "#e0a94a", floorColor: nil),
        Theme(id: "kitchen", name: "Kitchen Counter", blurb: "Slick marble countertops, toasters in the way, and a long fall to the floor.",
              kind: .platform, amplitude: 0, fairwayWidth: 11, fair: .counter, rough: .counter, bunker: nil, green: .rug, oob: .counter,
              gravity: normalGravity, wind: 0, sea: nil, floorY: -45, props: .kitchen,
              ponds: nil, bunkers: nil, craters: nil, bands: nil, gap: 9...18, segment: 50...95, step: 0,
              skyTop: "#d6f2ea", skyBottom: "#bfe7da", farColor: "#7fb7a8", flagColor: "#ff7a00", bandColor: "#4f9a8a", floorColor: "#e9e2d0"),
        Theme(id: "glacier", name: "Glacier Pass", blurb: "Ice runs forever, snow stops you dead, and crevasses swallow balls whole.",
              kind: .terrain, amplitude: 3, fairwayWidth: 13, fair: .ice, rough: .snow, bunker: .snow, green: .green, oob: .snow,
              gravity: normalGravity, wind: 1.2, sea: nil, floorY: nil, props: .pine,
              ponds: nil, bunkers: 2...4, craters: nil, bands: (.void, 1...2, 4...8), gap: 0...0, segment: 0...0, step: 0,
              skyTop: "#8fd0ff", skyBottom: "#f2fbff", farColor: "#cfe7f7", flagColor: "#ff4d6d", bandColor: "#4aa3d8", floorColor: nil),
        Theme(id: "lava", name: "Lava Lands", blurb: "Ash fairways over rivers of lava. Bring spare balls.",
              kind: .terrain, amplitude: 2.2, fairwayWidth: 12, fair: .ash, rough: .rock, bunker: .ash, green: .green, oob: .rock,
              gravity: normalGravity, wind: 0.8, sea: nil, floorY: nil, props: .rocks,
              ponds: nil, bunkers: nil, craters: nil, bands: (.lava, 1...2, 6...12), gap: 0...0, segment: 0...0, step: 0,
              skyTop: "#3a1232", skyBottom: "#ff7a45", farColor: "#4a1d35", flagColor: "#ffd23f", bandColor: "#d9452b", floorColor: nil),
        Theme(id: "moon", name: "Moon Base", blurb: "One-third gravity, zero wind, and craters everywhere.",
              kind: .terrain, amplitude: 2, fairwayWidth: 14, fair: .moon, rough: .moon, bunker: .dust, green: .turf, oob: .dust,
              gravity: 8, wind: 0, sea: nil, floorY: nil, props: .moon,
              ponds: nil, bunkers: nil, craters: 3...6, bands: (.void, 0...1, 6...10), gap: 0...0, segment: 0...0, step: 0,
              skyTop: "#05030f", skyBottom: "#1f1846", farColor: "#4b466a", flagColor: "#3a86ff", bandColor: "#5b4fbf", floorColor: nil),
        Theme(id: "cove", name: "Pirate Cove", blurb: "Island hopping over open sea, with beach sand and creaky docks.",
              kind: .terrain, amplitude: 1.4, fairwayWidth: 12, fair: .fair, rough: .rough, bunker: .sand, green: .green, oob: .sand,
              gravity: normalGravity, wind: 1.5, sea: -1.2, floorY: nil, props: .cove,
              ponds: nil, bunkers: 1...3, craters: nil, bands: (.water, 1...2, 8...16), gap: 0...0, segment: 0...0, step: 0,
              skyTop: "#4fcbff", skyBottom: "#d2f4ff", farColor: "#5aa36a", flagColor: "#111111", bandColor: "#1fa3c6", floorColor: nil),
    ]

    /// Looks for the real courses (RealCourses). Not in `all`, so the daily rotation never changes.
    public static let realCourseLooks: [Theme] = [
        Theme(id: "wasatch", name: "Wasatch Front", blurb: "Mountain courses along the Wasatch: tree-lined, bunkered, a canyon breeze.",
              kind: .terrain, amplitude: 2.4, fairwayWidth: 13, fair: .fair, rough: .rough, bunker: .sand, green: .green, oob: .oob,
              gravity: normalGravity, wind: 1, sea: nil, floorY: nil, props: .tree,
              ponds: nil, bunkers: nil, craters: nil, bands: nil, gap: 0...0, segment: 0...0, step: 0,
              skyTop: "#4fb4f5", skyBottom: "#e4f4ff", farColor: "#7f8fae", flagColor: "#ff4d4d", bandColor: "#3fa34d", floorColor: nil),
        Theme(id: "redrock", name: "Red Rock", blurb: "Desert golf in Utah's Dixie: green ribbons through red sand and rock.",
              kind: .terrain, amplitude: 1.8, fairwayWidth: 13, fair: .fair, rough: .rough, bunker: .sand, green: .green, oob: .dust,
              gravity: normalGravity, wind: 1.1, sea: nil, floorY: nil, props: .tree,
              ponds: nil, bunkers: nil, craters: nil, bands: nil, gap: 0...0, segment: 0...0, step: 0,
              skyTop: "#3aa6f0", skyBottom: "#ffe9cf", farColor: "#c4573a", flagColor: "#ffd23f", bandColor: "#d9452b", floorColor: nil),
        Theme(id: "coast", name: "Ocean Cliffs", blurb: "Cliff-top golf on the Pacific: cypress, crashing surf and a stiff sea breeze.",
              kind: .terrain, amplitude: 2, fairwayWidth: 13, fair: .fair, rough: .rough, bunker: .sand, green: .green, oob: .oob,
              gravity: normalGravity, wind: 1.3, sea: nil, floorY: nil, props: .tree,
              ponds: nil, bunkers: nil, craters: nil, bands: nil, gap: 0...0, segment: 0...0, step: 0,
              skyTop: "#5aaee8", skyBottom: "#eaf4f8", farColor: "#6f8a78", flagColor: "#ff4d4d", bandColor: "#2a7fa8", floorColor: nil),
        Theme(id: "lowcountry", name: "Florida Lakes", blurb: "Flat Florida golf through pines and palmettos, with water on nearly every hole.",
              kind: .terrain, amplitude: 1, fairwayWidth: 13, fair: .fair, rough: .rough, bunker: .sand, green: .green, oob: .oob,
              gravity: normalGravity, wind: 1.1, sea: nil, floorY: nil, props: .tree,
              ponds: nil, bunkers: nil, craters: nil, bands: nil, gap: 0...0, segment: 0...0, step: 0,
              skyTop: "#3aa6f0", skyBottom: "#f2fbff", farColor: "#3e7a4a", flagColor: "#ffd23f", bandColor: "#2d6f9a", floorColor: nil),
    ]

    public static func byID(_ id: String) -> Theme? { all.first { $0.id == id } ?? realCourseLooks.first { $0.id == id } }

    /// First course day of the weekly plan: 2026-12-28 (day 28), a Monday. Before it the eight worlds
    /// took turns in a fixed 8-day loop, and those days keep their courses. Same constant as core.js `WEEK_DAY`.
    public static let weeklyFromDay = 28

    /// How hard a world usually plays, shown next to today's course. From bot rounds (Dec 2026, after the
    /// bunker fix in Shots.inBunker): Living Room and Moon Base about 7 under par, Rooftops about 5 over,
    /// the rest between 4 under and even.
    public static func difficulty(_ id: String) -> String {
        switch id {
        case "house", "moon": return "Easy"
        case "city": return "Hard"
        default: return "Medium"
        }
    }

    /// The world for a given day. From `weeklyFromDay` each weekday has its own world:
    /// Mon Pinecrest Links, Tue Living Room / Kitchen Counter (alternate weeks), Wed Moon Base / Glacier Pass
    /// (alternate weeks), Thu Downtown Rooftops, Fri Pirate Cove, Sat Pinecrest Links (a real course once the
    /// leaderboard server can replay them), Sun Lava Lands. Before that, the old 8-day loop.
    public static func forDate(_ date: String) -> Theme {
        let day = CourseDate.dayNumber(date)
        if day >= weeklyFromDay {
            let k = day - weeklyFromDay, odd = (k / 7) % 2 == 1
            switch k % 7 {
            case 1: return byID(odd ? "kitchen" : "house")!
            case 2: return byID(odd ? "glacier" : "moon")!
            case 3: return byID("city")!
            case 4: return byID("cove")!
            case 6: return byID("lava")!
            default: return byID("links")!
            }
        }
        let n = all.count
        return all[((day % n) + n) % n]
    }
}
