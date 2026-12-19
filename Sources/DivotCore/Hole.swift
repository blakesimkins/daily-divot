import Foundation

public struct Box: Sendable {
    public var x, y, z: Double
    public var hx, hy, hz: Double   // half sizes
    public var yaw: Double
    public var surface: Surface
    public var kind: String
    /// True for fairway platforms (city/kitchen buildings and counters).
    public var ground = false
    /// True for the platform that holds the green.
    public var green = false
    public var color: String
}

public struct Cylinder: Sendable {
    public var x, z, r, y0, y1: Double
    public var surface: Surface
    public var kind: String = ""
    public var color: String = ""
}

public struct Bunker: Sendable { public var x, z, r, depth: Double }
public struct Crater: Sendable { public var x, z, r, depth: Double }
public struct Pond: Sendable { public var x, z, r: Double; public var base: Double = 0 }
/// A hazard strip across the hole (crevasse, lava river, sea channel).
public struct Band: Sendable {
    public var x, z, tx, tz, halfWidth: Double
    public var kind: BandKind
    public var base: Double = 0
}
public struct Decor: Sendable { public var kind: String; public var x, y, z, scale: Double }

public struct PathPoint: Sendable { public var x, z, tx, tz: Double }
public struct PathHit: Sendable { public var distance, t, tx, tz: Double }

/// One generated hole: layout, hazards, props and wind.
public final class Hole: @unchecked Sendable {
    public let theme: Theme
    public let par: Int
    /// Centre line of the hole from tee to cup, as (x, z) points.
    public internal(set) var path: [(x: Double, z: Double)]
    public internal(set) var length: Double
    public internal(set) var cup: Vec3
    public internal(set) var tee: Vec3
    public let fairwayHalfWidth: Double
    public let greenRadius: Double = 12
    public var gravity: Double { theme.gravity }
    public internal(set) var wind: (x: Double, z: Double) = (0, 0)
    /// Practice-round conditions (see `Conditions`); `.standard` for the daily and challenges.
    public internal(set) var conditions = Conditions.standard
    var baseWind: (x: Double, z: Double)?

    public internal(set) var boxes: [Box] = []
    public internal(set) var cylinders: [Cylinder] = []
    public internal(set) var bunkers: [Bunker] = []
    public internal(set) var ponds: [Pond] = []
    /// Real courses: the course's id and where this hole sits on it, for the real surroundings.
    public internal(set) var realCourseID: String?
    public internal(set) var placement: RealPlacement?
    public internal(set) var bands: [Band] = []
    public internal(set) var craters: [Crater] = []
    public internal(set) var decor: [Decor] = []
    /// Real courses: the mapped ground (fairways, greens, bunkers, woods...) in priority order. Empty for generated holes.
    public internal(set) var shapes: [RealShape] = []
    /// Real courses: the real ground's heights. nil means Dimple's own gentle hills.
    public internal(set) var dem: HeightGrid?
    /// Real courses: what the ground no outline covers looks like from the air. nil means unknown.
    public internal(set) var cover: RealCover?
    /// Real courses: cart paths (drawn only; they play as the ground under them).
    public internal(set) var cartPaths: [[(x: Double, z: Double)]] = []
    /// Real courses: the bunkers are white sand.
    public internal(set) var whiteSand = false
    /// Below this height a ball counts as gone (fallen off the world).
    public var lostBelow: Double { (dem?.lowest ?? 0) - 25 }

    var phase: [Double] = []
    var freq: [Double] = []
    var teeY: Double?
    var cupBase: Double?
    /// Courses from `HoleGenerator.breaksFromDay` on: greens have gentle breaks, and bunkers by the sea stay dry.
    /// Off: flat greens and the old bunkers, so earlier days replay exactly as they were played.
    public internal(set) var greenBreaks = false
    /// Courses from `HoleGenerator.spinFromDay` on: softer roll-out (more natural spin on the driver and
    /// iron, rough that grabs the ball) and mid-air swipe spin. Off: earlier days replay exactly as played.
    public internal(set) var spinRules = false
    /// Practice worlds (not scored online) get the spin rules on any date.
    public func useSpinRules() { spinRules = true }

    /// Bounciness and rolling friction of a surface on this hole, with its rules and conditions.
    func bounce(_ s: Surface) -> Double { conditions.bounce(s, base: spinRules ? Surface.softRough[s]?.e : nil) }
    func friction(_ s: Surface) -> Double { conditions.friction(s, base: spinRules ? Surface.softRough[s]?.mu : nil) }

    /// Ponds close enough for their banks to meet get the lowest of their levels, so they are one pond
    /// in the rules, the ground and the drawing. Same as core.js `joinPonds`.
    func joinPonds() {
        var changed = true
        while changed {
            changed = false
            for i in ponds.indices { for j in ponds.indices where j > i {
                let a = ponds[i], b = ponds[j]
                if hyp(a.x - b.x, a.z - b.z) < a.r + b.r + 8 && a.base != b.base {
                    let m = min(a.base, b.base); ponds[i].base = m; ponds[j].base = m; changed = true
                }
            } }
        }
    }

    init(theme: Theme, par: Int, path: [(x: Double, z: Double)]) {
        self.theme = theme
        self.par = par
        self.path = path
        var len = 0.0
        for i in 1..<path.count { len += hyp(path[i].x - path[i - 1].x, path[i].z - path[i - 1].z) }
        self.length = len
        let last = path[path.count - 1]
        self.cup = Vec3(last.x, 0, last.z)
        self.tee = .zero
        self.fairwayHalfWidth = theme.fairwayWidth + 4
    }

    // MARK: path helpers

    public func closestPath(_ x: Double, _ z: Double) -> PathHit {
        var best = PathHit(distance: 1e9, t: 0, tx: 0, tz: 1)
        var acc = 0.0
        let n = path.count
        for i in 1..<n {
            let a = path[i - 1], b = path[i]
            let ex = b.x - a.x, ez = b.z - a.z, l = hyp(ex, ez)
            let t = ((x - a.x) * ex + (z - a.z) * ez) / (l * l)
            let tc = clamp(t, 0, 1)
            let px = a.x + ex * tc, pz = a.z + ez * tc, d = hyp(x - px, z - pz)
            if d < best.distance {
                let tt = (i == 1 && t < 0) ? t : ((i == n - 1 && t > 1) ? t : tc)
                best = PathHit(distance: d, t: acc + tt * l, tx: ex / l, tz: ez / l)
            }
            acc += l
        }
        return best
    }

    public func point(at t: Double) -> PathPoint {
        var acc = 0.0
        let n = path.count
        for i in 1..<n {
            let a = path[i - 1], b = path[i]
            let l = hyp(b.x - a.x, b.z - a.z)
            if t <= acc + l || i == n - 1 {
                let k = clamp((t - acc) / l, 0, 1)
                return PathPoint(x: a.x + (b.x - a.x) * k, z: a.z + (b.z - a.z) * k, tx: (b.x - a.x) / l, tz: (b.z - a.z) / l)
            }
            acc += l
        }
        return PathPoint(x: 0, z: 0, tx: 0, tz: 1)
    }

    /// Point at distance t along the path, offset sideways (positive = left of travel).
    func along(_ t: Double, _ off: Double) -> PathPoint {
        let p = point(at: t)
        return PathPoint(x: p.x - p.tz * off, z: p.z + p.tx * off, tx: p.tx, tz: p.tz)
    }

    // MARK: terrain

    func baseHeight(_ x: Double, _ z: Double) -> Double {
        if theme.kind == .platform { return theme.floorY! }
        if let dem { return dem.height(x, z) }
        if theme.amplitude == 0 { return 0 }
        let f = freq, p = phase
        let v = theme.amplitude * (Trig.sin(x * f[0] + p[0]) * Trig.cos(z * f[1] + p[1]) + 0.45 * Trig.sin((x + z) * f[2] + p[2]) + 0.3 * Trig.cos((x - z) * f[1] * 0.7 + p[3]))
        if let sea = theme.sea { return max(v, sea + 1) }
        return v
    }

    /// Ground height at (x, z). For platform worlds this is the far-below floor.
    public func height(_ x: Double, _ z: Double) -> Double {
        if theme.kind == .platform { return theme.floorY! }
        var h = baseHeight(x, z)
        h = lerp(teeY ?? h, h, smoothstep(5, 12, hyp(x, z)))
        h = lerp((cupBase ?? h) + greenBreak(x, z), h, smoothstep(greenRadius, greenRadius + 8, hyp(x - cup.x, z - cup.z)))
        for b in bunkers {
            let d = hyp(x - b.x, z - b.z)
            if d < b.r { h -= b.depth * (1 - (d / b.r) * (d / b.r)) }
        }
        // Island worlds: a bunker dug below sea level filled with water. From the same day as the
        // sloped greens, bunkers keep a dry sand floor just above the sea. Same as core.js hAt.
        if greenBreaks, let sea = theme.sea, bunkers.contains(where: { hyp(x - $0.x, z - $0.z) < $0.r }) { h = max(h, sea + 0.35) }
        for c in craters {
            let d = hyp(x - c.x, z - c.z)
            if d < c.r { h -= c.depth * (1 - (d / c.r) * (d / c.r)) }
            else if d < c.r + 3 { h += 0.6 * Trig.sin((d - c.r) / 3 * Double.pi) }
        }
        for p in ponds {
            let d = hyp(x - p.x, z - p.z)
            if d < p.r + 4 { h = lerp(h, p.base - 4, 1 - smoothstep(p.r - 2, p.r + 4, d)) }
        }
        for b in bands {
            let a = abs((x - b.x) * b.tx + (z - b.z) * b.tz)
            if a < b.halfWidth + 4 {
                let k = 1 - smoothstep(b.halfWidth - 1, b.halfWidth + 3, a)
                h = lerp(h, b.kind == .void ? -60 : b.base - 4, k)
            }
        }
        if let sea = theme.sea {
            let c = closestPath(x, z), land = fairwayHalfWidth + 7, dc = hyp(x - cup.x, z - cup.z)
            h = lerp(h, sea - 4, min(smoothstep(land, land + 8, c.distance), smoothstep(greenRadius + 20, greenRadius + 28, dc)))
        }
        return h
    }

    /// The green's own rise and fall: a gentle tilt plus a soft roll, flat right around the cup.
    /// Built from the hole's terrain phases so no extra random numbers are drawn. Same formula as core.js `gBrk`.
    func greenBreak(_ x: Double, _ z: Double) -> Double {
        if !greenBreaks { return 0 }
        let dx = x - cup.x, dz = z - cup.z
        let a = phase[0] + phase[3]
        let tilt = 0.06 * (dx * Trig.sin(a) + dz * Trig.cos(a))
        let roll = 0.32 * Trig.sin(dx * 0.3 + phase[1]) * Trig.cos(dz * 0.26 + phase[2])
        return (tilt + roll) * smoothstep(1.2, 3.5, hyp(dx, dz))
    }

    func inBand(_ b: Band, _ x: Double, _ z: Double) -> Bool {
        abs((x - b.x) * b.tx + (z - b.z) * b.tz) < b.halfWidth
    }

    /// What the ground is made of at (x, z), for terrain worlds.
    public func surface(_ x: Double, _ z: Double) -> Surface {
        if !shapes.isEmpty { return realSurface(x, z) }
        if hyp(x - cup.x, z - cup.z) < greenRadius { return theme.green }
        for b in bunkers where hyp(x - b.x, z - b.z) < b.r - 0.3 { return theme.bunker ?? theme.rough }
        for c in craters where hyp(x - c.x, z - c.z) < c.r * 0.75 { return theme.bunker ?? theme.rough }
        let d = closestPath(x, z).distance
        if d < fairwayHalfWidth { return theme.fair }
        if d < fairwayHalfWidth + 10 { return theme.rough }
        return theme.oob
    }

    /// True where a real course has water: a mapped lake or pond, or the open sea on the coast.
    func realWater(_ x: Double, _ z: Double) -> Bool {
        if shapes.isEmpty { return false }
        for s in shapes where s.contains(x, z) {
            if s.kind == .water { return true }
            if s.kind != .woods && s.kind != .scrub && s.kind != .rough { return false }   // green, fairway, tee, bunker, rock on top
        }
        return theme.id == "coast" && cover?.kind(x, z) == RealCover.Kind.none
    }

    /// What the ground is made of on a real course: the top outline at (x, z), or the world's outside ground.
    func realSurface(_ x: Double, _ z: Double) -> Surface {
        // The teeing ground is always a good lie, even where the map has no tee box drawn.
        if hyp(x, z) < 6 { return theme.fair }
        for s in shapes where s.contains(x, z) {
            switch s.kind {
            case .green: return theme.green
            case .tee, .fairway: return theme.fair
            case .bunker: return theme.bunker ?? theme.rough
            case .rock: return .rock
            case .water, .rough, .woods, .scrub: return theme.rough
            }
        }
        switch cover?.kind(x, z) ?? .none {
        case .grass, .trees: return theme.rough
        case .dryGrass: return theme.id == "redrock" ? theme.oob : theme.rough
        case .rock: return .rock
        case .none, .desert, .redDirt, .houses: return theme.oob
        }
    }

    /// Height of the highest box top under (x, z), if any.
    public func top(_ x: Double, _ z: Double, groundOnly: Bool = false) -> Double? {
        var best: Double?
        for b in boxes {
            if groundOnly && !b.ground { continue }
            let lx = x - b.x, lz = z - b.z, c = Trig.cos(b.yaw), s = Trig.sin(b.yaw)
            let u = lx * c - lz * s, v = lx * s + lz * c
            if abs(u) <= b.hx && abs(v) <= b.hz {
                let y = b.y + b.hy
                if best == nil || y > best! { best = y }
            }
        }
        return best
    }
}
