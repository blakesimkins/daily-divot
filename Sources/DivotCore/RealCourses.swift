import Foundation

/// One hole of a real course, already in Dimple's frame: tee at (0, 0), pin straight ahead (+z), x to the right,
/// lengths in Dimple yards (real yards scaled to Dimple's shorter shots). Made by tools/osm_courses.py.
public struct RealHole: Sendable {
    /// The hole's number on the real course (1-18).
    public let number: Int
    public let par: Int
    /// The hole's real length along its line of play, in real yards.
    public let realYards: Int
    let path: [(x: Double, z: Double)]
    let bunkers: [(x: Double, z: Double, r: Double)]
    let ponds: [(x: Double, z: Double, r: Double)]
    /// The real ground around the hole: "<kind letter><x,z x,z ...>" outlines joined by ";", in priority order,
    /// plus "T<x,z ...>" for mapped single trees. See RealShape.Kind.
    let shapes: String
    /// Real ground heights: "x0,z0,step,nx,nz|" + base64 of little-endian Int16 heights in 1/20 yard, relative
    /// to the tee. Empty where there's no elevation data.
    let heights: String
    /// Ground cover read from aerial photos, for ground no outline covers: "x0,z0,step,nx,nz|" + base64 of runs
    /// along x, one byte each: class | (run - 1) << 3. See RealCover.
    var cover: String = ""
    /// The real course's bunkers are white sand.
    var whiteSand = false
    /// Where the hole sits on its course: "teeX,teeZ,ux,uz,teeMetres", the tee in the course's real yards
    /// (x east, z north, same origin as the course's surroundings), the unit direction to the pin, and the tee's
    /// height above sea level. Used to lay the real surroundings round the hole.
    let frame: String

    init(number: Int, par: Int, realYards: Int, path: [(x: Double, z: Double)], bunkers: [(x: Double, z: Double, r: Double)],
         ponds: [(x: Double, z: Double, r: Double)], shapes: String, heights: String, cover: String = "", whiteSand: Bool = false, frame: String = "") {
        self.number = number; self.par = par; self.realYards = realYards; self.path = path; self.bunkers = bunkers; self.ponds = ponds
        self.shapes = shapes; self.heights = heights; self.cover = cover; self.whiteSand = whiteSand; self.frame = frame
    }

    /// The hole's place on its course (see `frame`), or nil if the data has none.
    public var placement: RealPlacement? {
        let v = frame.split(separator: ",").compactMap { Double($0) }
        return v.count == 5 ? RealPlacement(teeX: v[0], teeZ: v[1], ux: v[2], uz: v[3], teeMetres: v[4]) : nil
    }

    func coverGrid() -> RealCover? {
        let parts = cover.split(separator: "|")
        guard parts.count == 2, let data = Data(base64Encoded: String(parts[1])) else { return nil }
        let h = parts[0].split(separator: ",").compactMap { Double($0) }
        guard h.count == 5 else { return nil }
        let nx = Int(h[3]), nz = Int(h[4])
        var cls: [UInt8] = []
        cls.reserveCapacity(nx * nz)
        for b in data { cls += repeatElement(b & 7, count: Int(b >> 3) + 1) }
        guard cls.count == nx * nz else { return nil }
        return RealCover(x0: h[0], z0: h[1], step: h[2], nx: nx, nz: nz, kinds: cls.map { RealCover.Kind(rawValue: $0) ?? .none })
    }

    func heightGrid() -> HeightGrid? {
        let parts = heights.split(separator: "|")
        guard parts.count == 2, let data = Data(base64Encoded: String(parts[1])) else { return nil }
        let h = parts[0].split(separator: ",").compactMap { Double($0) }
        guard h.count == 5 else { return nil }
        let values: [Double] = data.withUnsafeBytes { raw in
            (0..<(data.count / 2)).map { Double(Int16(littleEndian: raw.loadUnaligned(fromByteOffset: $0 * 2, as: Int16.self))) / 20 }
        }
        return HeightGrid(x0: h[0], z0: h[1], step: h[2], nx: Int(h[3]), nz: Int(h[4]), values: values)
    }

    func parsedShapes() -> (shapes: [RealShape], trees: [(x: Double, z: Double)], canopy: [(x: Double, z: Double, h: Double)],
                            paths: [[(x: Double, z: Double)]]) {
        var out: [RealShape] = [], trees: [(x: Double, z: Double)] = [], canopy: [(x: Double, z: Double, h: Double)] = []
        var paths: [[(x: Double, z: Double)]] = []
        for part in shapes.split(separator: ";") {
            guard let c = part.first else { continue }
            if c == "U" {
                for p in part.dropFirst().split(separator: " ") {
                    let v = p.split(separator: ",").compactMap { Double($0) }
                    if v.count == 3 { canopy.append((v[0], v[1], v[2])) }
                }
                continue
            }
            let rings: [[(x: Double, z: Double)]] = part.dropFirst().split(separator: "/").map { ring in
                ring.split(separator: " ").compactMap { p in
                    let v = p.split(separator: ",")
                    guard v.count == 2, let x = Double(v[0]), let z = Double(v[1]) else { return nil }
                    return (x, z)
                }
            }
            if c == "T" { trees += rings.flatMap { $0 } }
            else if c == "P" { if let p = rings.first, p.count > 1 { paths.append(p) } }
            else if let k = RealShape.Kind(rawValue: c), let first = rings.first, first.count > 2 {
                out.append(RealShape(kind: k, rings: rings.filter { $0.count > 2 }))
            }
        }
        return (out, trees, canopy, paths)
    }
}

/// Real ground heights on a regular grid in the hole's frame (bilinear between points, clamped at the edges).
public struct HeightGrid: Sendable {
    let x0, z0, step: Double
    let nx, nz: Int
    let values: [Double]
    public var lowest: Double { values.min() ?? 0 }

    public func height(_ x: Double, _ z: Double) -> Double {
        let fx = clamp((x - x0) / step, 0, Double(nx - 1) - 0.001), fz = clamp((z - z0) / step, 0, Double(nz - 1) - 0.001)
        let i = Int(fx), j = Int(fz), tx = fx - Double(i), tz = fz - Double(j)
        let a = values[j * nx + i], b = values[j * nx + i + 1], c = values[(j + 1) * nx + i], d = values[(j + 1) * nx + i + 1]
        return (a * (1 - tx) + b * tx) * (1 - tz) + (c * (1 - tx) + d * tx) * tz
    }
}

/// Ground cover from aerial photos on a regular grid in the hole's frame (nearest cell, none outside).
public struct RealCover: Sendable {
    public enum Kind: UInt8, Sendable {
        case none = 0, grass, dryGrass, trees, desert, redDirt, rock, houses
    }
    public let x0, z0, step: Double
    public let nx, nz: Int
    public let kinds: [Kind]

    public func kind(_ x: Double, _ z: Double) -> Kind {
        let i = Int(((x - x0) / step).rounded(.down)), j = Int(((z - z0) / step).rounded(.down))
        guard i >= 0, j >= 0, i < nx, j < nz else { return .none }
        return kinds[j * nx + i]
    }
}

/// One outline of real ground (a fairway, green, bunker, wood...), in the hole's frame. A shape can have
/// holes in it (a clearing in a wood): its later rings, which show the ground below.
public struct RealShape: Sendable {
    public enum Kind: Character, Sendable {
        case green = "g", tee = "t", bunker = "b", water = "w", fairway = "f", rough = "r", woods = "x", scrub = "s", rock = "k"
    }
    public let kind: Kind
    /// The outer ring, then any holes.
    public let rings: [[(x: Double, z: Double)]]
    public var pts: [(x: Double, z: Double)] { rings[0] }
    let minX, maxX, minZ, maxZ: Double

    init(kind: Kind, rings: [[(x: Double, z: Double)]]) {
        self.kind = kind; self.rings = rings
        let pts = rings[0]
        minX = pts.map(\.x).min()!; maxX = pts.map(\.x).max()!
        minZ = pts.map(\.z).min()!; maxZ = pts.map(\.z).max()!
    }

    public func contains(_ x: Double, _ z: Double) -> Bool {
        if x < minX || x > maxX || z < minZ || z > maxZ { return false }
        var inside = false
        for pts in rings {
            var j = pts.count - 1
            for i in 0..<pts.count {
                let a = pts[i], b = pts[j]
                if (a.z > z) != (b.z > z) && x < (b.x - a.x) * (z - a.z) / (b.z - a.z) + a.x { inside.toggle() }
                j = i
            }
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
    /// The nine played when the player hasn't picked one (the course's best known nine).
    public let defaultNine: RealNine
    /// The holes in play: one nine or all 18 (see `RealCourses.byID`).
    public let holes: [RealHole]
    /// Which holes these are.
    public let nine: RealNine
    /// Every hole the course has (9 or 18).
    let allHoles: [RealHole]

    init(id: String, name: String, city: String, theme: String, osm: String, nine: RealNine, holes: [RealHole]) {
        self.id = id; self.name = name; self.city = city; self.theme = theme; self.osm = osm
        self.allHoles = holes
        self.defaultNine = holes.count > 9 ? nine : .front
        self.nine = self.defaultNine
        self.holes = self.defaultNine == .back ? Array(holes.dropFirst(9).prefix(9)) : Array(holes.prefix(9))
    }

    private init(_ c: RealCourse, nine: RealNine) {
        id = c.id; name = c.name; city = c.city; theme = c.theme; osm = c.osm; defaultNine = c.defaultNine
        allHoles = c.allHoles
        self.nine = nine
        switch nine {
        case .front: holes = Array(c.allHoles.prefix(9))
        case .back: holes = Array(c.allHoles.dropFirst(9).prefix(9))
        case .all: holes = c.allHoles
        }
    }

    /// The same course with another choice of holes (the front nine when it only has nine).
    public func playing(_ n: RealNine) -> RealCourse { RealCourse(self, nine: hasEighteen ? n : .front) }

    /// True for a full 18-hole course: the player can pick the front nine, the back nine or all 18.
    public var hasEighteen: Bool { allHoles.count >= 18 }
    /// The world id that plays this choice of holes: the bare course id for its usual nine, else "id:back" and so on.
    public var worldID: String { nine == defaultNine ? id : "\(id):\(nine.rawValue)" }

    public var themeValue: Theme { Themes.byID(theme) ?? Themes.all[0] }
    public var par: Int { holes.reduce(0) { $0 + $1.par } }
    public var realYards: Int { holes.reduce(0) { $0 + $1.realYards } }
}

/// Where a real hole sits on its course, to turn the course's real yards (x east, z north) and metres
/// above sea level into the hole's game frame (tee at 0, pin along +z, scaled to Dimple yards).
public struct RealPlacement: Sendable {
    public let teeX, teeZ, ux, uz, teeMetres: Double
    /// Real yards to game yards (tools/osm_courses.py SCALE).
    public static let scale = 0.75

    /// A point on the course (real yards) and its height (metres) in the hole's frame.
    public func game(_ x: Double, _ z: Double, metres: Double) -> (x: Double, y: Double, z: Double) {
        let px = x - teeX, pz = z - teeZ, s = Self.scale
        return ((px * uz - pz * ux) * s, (metres - teeMetres) / 0.9144 * s, (px * ux + pz * uz) * s)
    }
}

/// Which holes of a real course a round plays.
public enum RealNine: String, Sendable, CaseIterable {
    case front, back, all

    public var label: String {
        switch self {
        case .front: return "Front 9"
        case .back: return "Back 9"
        case .all: return "All 18"
        }
    }
}

public enum RealCourses {
    /// Every real course, each on its usual nine.
    public static var all: [RealCourse] { data }
    /// A course by world id: "goldmill" (its usual nine), "goldmill:front", "goldmill:back" or "goldmill:all".
    public static func byID(_ id: String) -> RealCourse? {
        let parts = id.split(separator: ":", maxSplits: 1).map(String.init)
        guard let c = data.first(where: { $0.id == parts[0] }) else { return nil }
        if parts.count == 2 {
            guard let n = RealNine(rawValue: parts[1]) else { return nil }
            return c.playing(n)
        }
        return c
    }
    /// The course id in a world id ("goldmill:all" -> "goldmill").
    public static func baseID(_ world: String) -> String { String(world.split(separator: ":").first ?? Substring(world)) }
    /// OpenStreetMap's licence asks for this wherever the data is shown.
    public static let credit = "Map data © OpenStreetMap contributors"
    /// How much real ground is drawn round a hole, in game yards: beside the path's widest point,
    /// behind the tee and past the cup. tools/osm_courses.py clips the map to the same box (SIDE, BACK, PAST).
    public static let side = 110.0, back = 75.0, past = 80.0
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
        H.wind = (Trig.sin(wa) * ws, Trig.cos(wa) * ws)
        let parsed = rh.parsedShapes()
        H.shapes = parsed.shapes
        H.dem = rh.heightGrid()
        H.cover = rh.coverGrid()
        H.cartPaths = parsed.paths
        H.whiteSand = rh.whiteSand
        H.placement = rh.placement
        H.bunkers = rh.bunkers.map { Bunker(x: $0.x, z: $0.z, r: $0.r, depth: 1.3) }
        H.ponds = rh.ponds.map { Pond(x: $0.x, z: $0.z, r: $0.r) }
        H.greenBreaks = true
        H.teeY = H.baseHeight(0, 0)
        H.cupBase = H.baseHeight(H.cup.x, H.cup.z)
        for i in H.ponds.indices { H.ponds[i].base = H.baseHeight(H.ponds[i].x, H.ponds[i].z) }
        H.joinPonds()
        H.cup.y = H.height(H.cup.x, H.cup.z)
        H.tee.y = H.height(0, 0)
        placeTrees(H, mapped: parsed.trees, canopy: parsed.canopy, &r)
        _ = len
        return H
    }
}

extension HoleGenerator {
    /// Trees only where the map has them: single mapped trees, woods filled in, and a sprinkle of bushes in scrub.
    /// Nothing on fairways, greens, tees, bunkers or water, and the tee and green stay clear.
    static func placeTrees(_ H: Hole, mapped: [(x: Double, z: Double)], canopy: [(x: Double, z: Double, h: Double)], _ r: inout SeededRandom) {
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
        func tree(_ x: Double, _ z: Double, _ s: Double, real: Bool = false) {
            let y = H.height(x, z)
            H.cylinders.append(Cylinder(x: x, z: z, r: 0.7 * s, y0: y - 1, y1: y + 5 * s, surface: .wood))
            H.decor.append(Decor(kind: H.theme.props == .pine ? "pine" : (real ? "realtree" : "tree"), x: x, y: y, z: z, scale: s))
        }
        // Lava fields near play get low 3D rock clumps, so the rock stays sharp close to the camera
        // (the ground picture alone blurs up close). Looks only: they don't stop the ball.
        var placed = 0
        var t = 4.0
        while t < H.length && placed < 70 {
            for side in [-1.0, 1.0] {
                let p = H.along(t, (14 + r.next() * 30) * side), x = p.x, z = p.z
                if H.surface(x, z) == .rock && open(x, z) {
                    H.decor.append(Decor(kind: "lavarock", x: x, y: H.height(x, z), z: z, scale: 0.6 + r.next() * 0.9))
                    placed += 1
                }
            }
            t += 5
        }
        // And thickly in front of the tee, where the camera is closest (off the tee box and fairway).
        var k = 0
        while k < 220 && placed < 150 {
            let t = 8 + r.next() * 85, p = H.along(t, (r.next() * 2 - 1) * 40)
            // Well inside the lava: a few yards clear of the rough and fairway edges.
            let deep = [(0.0, 0.0), (4.0, 0.0), (-4.0, 0.0), (0.0, 4.0), (0.0, -4.0)].allSatisfy { H.surface(p.x + $0.0, p.z + $0.1) == .rock }
            if deep && open(p.x, p.z) {
                H.decor.append(Decor(kind: "lavarock", x: p.x, y: H.height(p.x, p.z), z: p.z, scale: 0.6 + r.next() * 1.1))
                placed += 1
            }
            k += 1
        }
        // Real tree tops from the canopy map, sized by their height (4 m is a small tree, 20 m a big one).
        if !canopy.isEmpty {
            // Not right on the line of play near the tee, where a real tree would only hide the shot.
            for t in canopy where open(t.x, t.z) && !(hyp(t.x, t.z) < 90 && H.closestPath(t.x, t.z).distance < 6) { tree(t.x, t.z, clamp(0.45 + (t.h - 4) * 0.06, 0.45, 1.5), real: true) }
            return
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
