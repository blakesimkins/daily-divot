import Foundation

/// One hole of a real course, already in Dimple's frame: tee at (0, 0), pin straight ahead (+z), x to the right,
/// lengths in Dimple yards (real yards scaled to Dimple's shorter shots). Made by tools/osm_courses.py.
public struct RealHole: Sendable {
    public let par: Int
    /// The hole's real length along its line of play, in real yards.
    public let realYards: Int
    let path: [(x: Double, z: Double)]
    let bunkers: [(x: Double, z: Double, r: Double)]
    let ponds: [(x: Double, z: Double, r: Double)]
}

/// A course built from OpenStreetMap: the real holes' shape, par, bunkers and water.
/// Greens, fairway width and the gentle hills stay Dimple's own.
public struct RealCourse: Sendable, Identifiable {
    public let id: String
    public let name: String
    public let city: String
    let theme: String
    /// The course's OpenStreetMap element, for the credit line.
    public let osm: String
    public let holes: [RealHole]

    public var themeValue: Theme { Themes.byID(theme) ?? Themes.all[0] }
    public var par: Int { holes.reduce(0) { $0 + $1.par } }
    public var realYards: Int { holes.reduce(0) { $0 + $1.realYards } }
}

public enum RealCourses {
    public static var all: [RealCourse] { data }
    public static func byID(_ id: String) -> RealCourse? { data.first { $0.id == id } }
    /// OpenStreetMap's licence asks for this wherever the data is shown.
    public static let credit = "Map data © OpenStreetMap contributors"
}

extension HoleGenerator {
    /// A real hole. The layout is fixed; the hills and trees are the same every time (seeded by the course and hole),
    /// and the wind changes each day.
    static func real(theme th: Theme, hole rh: RealHole, rng r: inout SeededRandom, wind wr: inout SeededRandom) -> Hole {
        let H = Hole(theme: th, par: rh.par, path: rh.path)
        let len = H.length
        H.phase = (0..<4).map { _ in r.next() * 6.3 }
        H.freq = [0.018 + r.next() * 0.012, 0.02 + r.next() * 0.012, 0.045 + r.next() * 0.02]
        let ws = (wr.next() * 2 - 1) * 3.5 * th.wind, wa = wr.next() * Double.pi * 2
        H.wind = (sin(wa) * ws, cos(wa) * ws)
        H.bunkers = rh.bunkers.map { Bunker(x: $0.x, z: $0.z, r: $0.r, depth: 1.3) }
        H.ponds = rh.ponds.map { Pond(x: $0.x, z: $0.z, r: $0.r) }
        H.greenBreaks = true
        H.teeY = H.baseHeight(0, 0)
        H.cupBase = H.baseHeight(H.cup.x, H.cup.z)
        for i in H.ponds.indices { H.ponds[i].base = H.baseHeight(H.ponds[i].x, H.ponds[i].z) }
        H.joinPonds()
        H.cup.y = H.height(H.cup.x, H.cup.z)
        H.tee.y = H.height(0, 0)
        PropPlacer.place(H, &r) { t in t > 35 && t < len - 28 }
        return H
    }
}
