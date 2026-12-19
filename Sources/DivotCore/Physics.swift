import Foundation

/// How a physics step ended a shot.
public enum ShotOutcome: String, Codable, Sendable {
    case holed, water, lava, out, rest
}

public struct Ball: Sendable {
    public static let radius = 0.35

    public var position = Vec3.zero
    public var velocity = Vec3.zero
    public var spin = 0.0
    /// Mid-air swipe spin waiting for the first landing: positive = backspin, negative = topspin (see `Physics.swipe`).
    public var swipe = 0.0
    /// The ball has touched down since it was struck (a swipe no longer counts).
    public var landed = false
    public var airborne = false
    /// Times the ball has hit the flagstick (for a sound and a buzz).
    public var pinHits = 0
    /// Times the ball has knocked hard into the side of something solid (furniture, a barrel, a rock), for a pop-up word.
    /// Only counted; it changes nothing about the bounce.
    public var bonks = 0
    public var lie: Surface = .fair
    /// Ground normal under the ball at its last contact.
    public var normal = Vec3(0, 1, 0)
    var restTime = 0.0
    var flightTime = 0.0

    public init(at p: Vec3 = .zero) { position = p }
}

/// Fixed-step ball physics: 240 steps per second, matching the web game.
public enum Physics {
    public static let stepsPerSecond = 240.0
    public static let dt = 1.0 / stepsPerSecond
    static let R = Ball.radius

    static func groundInfo(_ H: Hole, _ x: Double, _ z: Double) -> (h: Double, nx: Double, ny: Double, nz: Double) {
        let h = H.height(x, z), e = 0.4
        let nx = H.height(x - e, z) - H.height(x + e, z), nz = H.height(x, z - e) - H.height(x, z + e), ny = 2 * e
        let l = hyp(nx, ny, nz)
        return (h, nx / l, ny / l, nz / l)
    }

    @inline(__always) static func sign(_ v: Double) -> Double { v > 0 ? 1 : (v < 0 ? -1 : 0) }

    /// A swipe while the ball is in the air: `dir` 1 = backspin (swipe down), -1 = topspin (swipe up).
    /// Full strength while the ball is still climbing, half on the way down, nothing once it has landed,
    /// and only one per shot. Returns the strength applied (0 if the swipe doesn't count). Same as core.js `swipe`.
    @discardableResult
    public static func swipe(_ H: Hole, _ b: inout Ball, club: Club, dir: Int) -> Double {
        guard H.spinRules, club.swipeStrength > 0, b.airborne, !b.landed, b.swipe == 0, dir == 1 || dir == -1 else { return 0 }
        let k = b.velocity.y > 0 ? 1.0 : 0.5
        b.swipe = Double(dir) * k * club.swipeStrength
        return k
    }

    /// On the first landing, a swipe changes the ball's run the same on any surface: backspin takes
    /// speed off, and enough of it pulls the ball back. (`f` is what the bounce left of the speed along the ground.)
    static func spinKick(_ b: inout Ball, dec: Double, f: Double, _ tvx: Double, _ tvy: Double, _ tvz: Double) {
        let tl = hyp(tvx, tvy, tvz) * f
        if tl < 1e-6 { return }
        let v2 = tl * tl - b.swipe * 2 * dec
        let m = (v2 >= 0 ? v2.squareRoot() : -(-v2).squareRoot()) / tl - 1
        b.velocity.x += tvx * f * m; b.velocity.y += tvy * f * m; b.velocity.z += tvz * f * m
    }

    /// Advance the ball one step. Returns an outcome when the shot is over.
    public static func step(_ H: Hole, _ b: inout Ball, dt: Double = Physics.dt) -> ShotOutcome? {
        let G = H.gravity, th = H.theme
        b.velocity.y -= G * dt
        if b.airborne { b.velocity.x += H.wind.x * dt; b.velocity.z += H.wind.z * dt }
        b.position.x += b.velocity.x * dt; b.position.y += b.velocity.y * dt; b.position.z += b.velocity.z * dt

        var floor: Surface?
        var fn = Vec3(0, 1, 0)
        var any = false

        func contact(_ nx: Double, _ ny: Double, _ nz: Double, _ pen: Double, _ s: Surface) {
            b.position.x += nx * pen; b.position.y += ny * pen; b.position.z += nz * pen
            any = true
            let vn = b.velocity.x * nx + b.velocity.y * ny + b.velocity.z * nz
            if vn < 0 {
                let hard = -vn > 2.5, e = hard ? H.bounce(s) : 0
                b.velocity.x -= (1 + e) * vn * nx; b.velocity.y -= (1 + e) * vn * ny; b.velocity.z -= (1 + e) * vn * nz
                if hard {
                    let vn2 = b.velocity.x * nx + b.velocity.y * ny + b.velocity.z * nz
                    let tvx = b.velocity.x - vn2 * nx, tvy = b.velocity.y - vn2 * ny, tvz = b.velocity.z - vn2 * nz
                    let mu = H.friction(s)
                    let k = min(0.9, mu * 0.18 + b.spin)
                    b.spin *= 0.35
                    b.velocity.x -= tvx * k; b.velocity.y -= tvy * k; b.velocity.z -= tvz * k
                    if b.swipe != 0 {
                        if ny > 0.55 { spinKick(&b, dec: mu * G, f: 1 - k, tvx, tvy, tvz) }
                        b.swipe = 0
                    }
                    b.landed = true
                }
            }
            if ny > 0.55 { floor = s; fn = Vec3(nx, ny, nz) }
        }

        if th.kind == .terrain || b.position.y < th.floorY! + 5 {
            let g = groundInfo(H, b.position.x, b.position.z)
            let gap = (b.position.y - g.h) * g.ny
            if gap < R { contact(g.nx, g.ny, g.nz, R - gap, th.kind == .platform ? .floor : H.surface(b.position.x, b.position.z)) }
        }

        for o in H.boxes {
            let lx = b.position.x - o.x, ly = b.position.y - o.y, lz = b.position.z - o.z
            let reach = o.hx + o.hz + R
            if abs(ly) > o.hy + R || lx * lx + lz * lz > reach * reach { continue }
            let c = Trig.cos(o.yaw), s = Trig.sin(o.yaw)
            let u = lx * c - lz * s, v = lx * s + lz * c
            let cu = clamp(u, -o.hx, o.hx), cy = clamp(ly, -o.hy, o.hy), cv = clamp(v, -o.hz, o.hz)
            let du = u - cu, dy = ly - cy, dv = v - cv, d = hyp(du, dy, dv)
            if d < R {
                var nu = 0.0, ny = 0.0, nv = 0.0, pen: Double
                if d > 1e-6 {
                    nu = du / d; ny = dy / d; nv = dv / d; pen = R - d
                } else {
                    let ex = [o.hx - abs(u), o.hy - abs(ly), o.hz - abs(v)]
                    let m = ex.min()!
                    if m == ex[1] { ny = sign(ly) == 0 ? 1 : sign(ly) }
                    else if m == ex[0] { nu = sign(u) == 0 ? 1 : sign(u) }
                    else { nv = sign(v) == 0 ? 1 : sign(v) }
                    pen = m + R
                }
                let nx = nu * c + nv * s, nz = -nu * s + nv * c
                if ny < 0.5 && b.velocity.x * nx + b.velocity.y * ny + b.velocity.z * nz < -4 { b.bonks += 1 }
                var sf = o.surface
                if o.ground && ny > 0.5 {
                    sf = o.green && hyp(b.position.x - H.cup.x, b.position.z - H.cup.z) < H.greenRadius ? th.green : th.fair
                }
                contact(nx, ny, nz, pen, sf)
            }
        }

        for o in H.cylinders {
            let dx = b.position.x - o.x, dz = b.position.z - o.z, d = hyp(dx, dz)
            if d > o.r + R || b.position.y < o.y0 - R || b.position.y > o.y1 + R { continue }
            if b.position.y > o.y1 {
                if d < o.r { contact(0, 1, 0, o.y1 + R - b.position.y, o.surface) }
                else {
                    let ex = b.position.x - (o.x + dx / d * o.r), ez = b.position.z - (o.z + dz / d * o.r), ey = b.position.y - o.y1
                    let dd = hyp(ex, ey, ez)
                    if dd < R && dd > 1e-6 { contact(ex / dd, ey / dd, ez / dd, R - dd, o.surface) }
                }
            } else if d > 1e-6 {
                if (b.velocity.x * dx + b.velocity.z * dz) / d < -4 { b.bonks += 1 }
                contact(dx / d, 0, dz / d, o.r + R - d, o.surface)
            }
        }

        // The flagstick: a thin pole a flying ball can clank off. It loses most of its speed and drops near the hole.
        if b.airborne {
            let dx = b.position.x - H.cup.x, dz = b.position.z - H.cup.z, d = hyp(dx, dz), pr = 0.15
            if d < pr + R && d > 1e-6 && b.position.y > H.cup.y + R && b.position.y < H.cup.y + 9 {
                let nx = dx / d, nz = dz / d, vn = b.velocity.x * nx + b.velocity.z * nz
                b.position.x += nx * (pr + R - d); b.position.z += nz * (pr + R - d)
                if vn < 0 {
                    b.velocity.x -= 1.3 * vn * nx; b.velocity.z -= 1.3 * vn * nz
                    b.velocity.x *= 0.35; b.velocity.z *= 0.35
                    b.spin = 0
                    b.swipe = 0
                    b.landed = true
                    b.pinHits += 1
                }
            }
        }
        b.airborne = !any
        if let fl = floor {
            b.landed = true
            let vn = b.velocity.x * fn.x + b.velocity.y * fn.y + b.velocity.z * fn.z
            let tx = b.velocity.x - vn * fn.x, ty = b.velocity.y - vn * fn.y, tz = b.velocity.z - vn * fn.z
            let tl = hyp(tx, ty, tz), dec = H.friction(fl) * G * dt
            let k = tl <= dec ? 0 : (tl - dec) / tl
            b.velocity = Vec3(vn * fn.x + tx * k, vn * fn.y + ty * k, vn * fn.z + tz * k)
            b.lie = fl
            b.normal = fn
        }

        let p = b.position
        let sp = hyp(b.velocity.x, b.velocity.y, b.velocity.z)
        if floor != nil && hyp(p.x - H.cup.x, p.z - H.cup.z) < 1.5 && sp < 16 && abs(p.y - R - H.cup.y) < 0.6 { return .holed }
        if let sea = th.sea, p.y < sea { return .water }
        for q in H.ponds where p.y < q.base - 1 && hyp(p.x - q.x, p.z - q.z) < q.r + 2 { return .water }
        // Real courses: a ball that comes down anywhere in a mapped lake (or the open sea) is wet, not just in the pond circles.
        if floor != nil && H.realWater(p.x, p.z) { return .water }
        for bd in H.bands where bd.kind != .void && p.y < bd.base - 1.2 && H.inBand(bd, p.x, p.z) {
            return bd.kind == .lava ? .lava : .water
        }
        if p.y < (th.kind == .platform ? th.floorY! + R + 0.5 : H.lostBelow) { return .out }
        let cp = H.closestPath(p.x, p.z)
        // Real courses play their real width: out only well away from the hole (practice only, so the daily's rule is unchanged).
        let offLimit = H.shapes.isEmpty ? 30.0 : 70.0
        if cp.distance > H.fairwayHalfWidth + 70 || (floor != nil && cp.distance > H.fairwayHalfWidth + offLimit) || cp.t < -80 || cp.t > H.length + 90 {
            return .out
        }
        if floor != nil && sp < 0.35 {
            b.restTime += dt
            if b.restTime > 0.35 { return .rest }
        } else {
            b.restTime = 0
        }
        b.flightTime += dt
        if b.flightTime > 30 { return .rest }
        return nil
    }
}
