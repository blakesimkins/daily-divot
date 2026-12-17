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
    /// The real ground around the hole: "<kind letter><x,z x,z ...>" outlines joined by ";", in priority order,
    /// plus "T<x,z ...>" for mapped single trees. See RealShape.Kind.
    let shapes: String

    func parsedShapes() -> (shapes: [RealShape], trees: [(x: Double, z: Double)]) {
        var out: [RealShape] = [], trees: [(x: Double, z: Double)] = []
        for part in shapes.split(separator: ";") {
            guard let c = part.first else { continue }
            let pts: [(x: Double, z: Double)] = part.dropFirst().split(separator: " ").compactMap { p in
                let v = p.split(separator: ",")
                guard v.count == 2, let x = Double(v[0]), let z = Double(v[1]) else { return nil }
                return (x, z)
            }
            if c == "T" { trees += pts } else if let k = RealShape.Kind(rawValue: c), pts.count > 2 { out.append(RealShape(kind: k, pts: pts)) }
        }
        return (out, trees)
    }
}

/// One outline of real ground (a fairway, green, bunker, wood...), in the hole's frame.
public struct RealShape: Sendable {
    public enum Kind: Character, Sendable {
        case green = "g", tee = "t", bunker = "b", water = "w", fairway = "f", rough = "r", woods = "x", scrub = "s", rock = "k"
    }
    public let kind: Kind
    public let pts: [(x: Double, z: Double)]
    let minX, maxX, minZ, maxZ: Double

    init(kind: Kind, pts: [(x: Double, z: Double)]) {
        self.kind = kind; self.pts = pts
        minX = pts.map(\.x).min()!; maxX = pts.map(\.x).max()!
        minZ = pts.map(\.z).min()!; maxZ = pts.map(\.z).max()!
    }

    public func contains(_ x: Double, _ z: Double) -> Bool {
        if x < minX || x > maxX || z < minZ || z > maxZ { return false }
        var inside = false
        var j = pts.count - 1
        for i in 0..<pts.count {
            let a = pts[i], b = pts[j]
            if (a.z > z) != (b.z > z) && x < (b.x - a.x) * (z - a.z) / (b.z - a.z) + a.x { inside.toggle() }
            j = i
        }
        return inside
    }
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
        let parsed = rh.parsedShapes()
        H.shapes = parsed.shapes
        H.bunkers = rh.bunkers.map { Bunker(x: $0.x, z: $0.z, r: $0.r, depth: 1.3) }
        H.ponds = rh.ponds.map { Pond(x: $0.x, z: $0.z, r: $0.r) }
        H.greenBreaks = true
        H.teeY = H.baseHeight(0, 0)
        H.cupBase = H.baseHeight(H.cup.x, H.cup.z)
        for i in H.ponds.indices { H.ponds[i].base = H.baseHeight(H.ponds[i].x, H.ponds[i].z) }
        H.joinPonds()
        H.cup.y = H.height(H.cup.x, H.cup.z)
        H.tee.y = H.height(0, 0)
        placeTrees(H, mapped: parsed.trees, &r)
        _ = len
        return H
    }
}

extension HoleGenerator {
    /// Trees only where the map has them: single mapped trees, woods filled in, and a sprinkle of bushes in scrub.
    /// Nothing on fairways, greens, tees, bunkers or water, and the tee and green stay clear.
    static func placeTrees(_ H: Hole, mapped: [(x: Double, z: Double)], _ r: inout SeededRandom) {
        func open(_ x: Double, _ z: Double) -> Bool {
            if hyp(x, z) < 10 || hyp(x - H.cup.x, z - H.cup.z) < H.greenRadius + 4 { return false }
            if H.ponds.contains(where: { hyp(x - $0.x, z - $0.z) < $0.r + 3 }) { return false }
            for s in H.shapes where s.contains(x, z) {
                switch s.kind {
                case .green, .tee, .bunker, .water, .fairway: return false
                default: return true
                }
            }
            return true
        }
        func tree(_ x: Double, _ z: Double, _ s: Double) {
            let y = H.height(x, z)
            H.cylinders.append(Cylinder(x: x, z: z, r: 0.7 * s, y0: y - 1, y1: y + 5 * s, surface: .wood))
            H.decor.append(Decor(kind: H.theme.props == .pine ? "pine" : "tree", x: x, y: y, z: z, scale: s))
        }
        for p in mapped where open(p.x, p.z) { tree(p.x, p.z, 0.8 + r.next() * 0.6) }
        for s in H.shapes where s.kind == .woods || s.kind == .scrub {
            let step = s.kind == .woods ? 9.0 : 16.0
            var x = s.minX + step / 2
            while x < s.maxX {
                var z = s.minZ + step / 2
                while z < s.maxZ {
                    let jx = x + (r.next() - 0.5) * step * 0.8, jz = z + (r.next() - 0.5) * step * 0.8
                    let sc = s.kind == .woods ? 0.8 + r.next() * 0.6 : 0.45 + r.next() * 0.3
                    // A point counts only if this outline is the top one there (a fairway cut through woods stays clear).
                    if s.contains(jx, jz) && open(jx, jz) && H.shapes.first(where: { $0.contains(jx, jz) })?.kind == s.kind { tree(jx, jz, sc) }
                    z += step
                }
                x += step
            }
        }
    }
}
