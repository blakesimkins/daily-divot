import Foundation

/// Shot helpers: launch velocity, aim suggestions, drops and settling.
public enum Shots {
    static let R = Ball.radius

    /// Launch velocity for a club at power 0...1 toward `yaw` (radians, 0 = +z).
    public static func launchVelocity(_ H: Hole, _ ball: Ball, club: Club, power p: Double, yaw: Double) -> Vec3 {
        var v = club.speed * p * (H.gravity / normalGravity).squareRoot()
        if club != .putter {
            let sandy = ball.lie == .sand || ball.lie == .dust
            v *= sandy ? (club == .wedge ? 0.85 : 0.55) : (ball.lie.roughFactor ?? 1)
        }
        let dx = Trig.sin(yaw), dz = Trig.cos(yaw)
        if club == .putter {
            let n = ball.normal
            let dn = dx * n.x + dz * n.z
            let tx = dx - dn * n.x, ty = -dn * n.y, tz = dz - dn * n.z
            var l = hyp(tx, ty, tz)
            if l == 0 { l = 1 }
            return Vec3(tx / l * v, ty / l * v, tz / l * v)
        }
        let a = club.loft * Double.pi / 180
        return Vec3(dx * v * Trig.cos(a), v * Trig.sin(a), dz * v * Trig.cos(a))
    }

    /// Start a shot: sets velocity, spin and flight state.
    public static func strike(_ H: Hole, _ ball: inout Ball, club: Club, power: Double, yaw: Double) {
        ball.velocity = launchVelocity(H, ball, club: club, power: power, yaw: yaw)
        ball.position.y += 0.02
        ball.restTime = 0
        ball.flightTime = 0
        ball.airborne = club != .putter
        ball.spin = H.spinRules ? club.softSpin : club.spin
        ball.swipe = 0
        ball.landed = false
    }

    /// Rough carry (full swings) or roll (putter) in yards, ignoring wind and bounces.
    public static func estimate(_ H: Hole, _ ball: Ball, club: Club, power: Double) -> (yards: Int, isRoll: Bool) {
        let v = launchVelocity(H, ball, club: club, power: power, yaw: 0)
        let sp = hyp(v.x, v.y, v.z)
        if club == .putter {
            return (Int((sp * sp / (2 * H.friction(ball.lie) * H.gravity)).rounded()), true)
        }
        let a = club.loft * Double.pi / 180
        return (Int((sp * sp * Trig.sin(2 * a) / H.gravity).rounded()), false)
    }

    /// Let a placed ball drop onto the ground and stop.
    public static func settle(_ H: Hole, _ ball: inout Ball) {
        for _ in 0..<240 {
            ball.velocity.x = 0; ball.velocity.z = 0
            let r = Physics.step(H, &ball)
            if let r, r != .rest { break }
        }
        ball.velocity = .zero
    }

    public static func onGreen(_ H: Hole, _ ball: Ball) -> Bool { ball.lie == H.theme.green }

    /// Is the ball sitting in a bunker (or a moon crater)? Lava Lands' bunkers are ash like its fairway and
    /// Glacier Pass's are snow like its rough, so on Dimple's own worlds the ball must be inside a bunker or crater,
    /// not just on the same kind of ground. (Before this, every ash fairway lie counted as a bunker: the game
    /// picked the iron and the iron swung the short wedge from 300 yards.)
    public static func inBunker(_ H: Hole, _ ball: Ball) -> Bool {
        guard let bunker = H.theme.bunker, ball.lie == bunker else { return false }
        if !H.shapes.isEmpty { return true }   // real courses: sand only where the map has a bunker
        let p = ball.position
        return H.bunkers.contains { hyp(p.x - $0.x, p.z - $0.z) < $0.r } || H.craters.contains { hyp(p.x - $0.x, p.z - $0.z) < $0.r * 0.8 }
    }

    public static func suggestedClub(_ H: Hole, _ ball: Ball) -> Club {
        let d = hyp(H.cup.x - ball.position.x, H.cup.z - ball.position.z)
        if onGreen(H, ball) { return .putter }
        if inBunker(H, ball) { return .wedge }
        if d > 165 { return .driver }
        if d > 90 { return .iron }
        return .wedge
    }

    public static func suggestedYaw(_ H: Hole, _ ball: Ball) -> Double {
        let p = ball.position
        if onGreen(H, ball) || hyp(p.x - H.cup.x, p.z - H.cup.z) < 60 { return Trig.atan2(H.cup.x - p.x, H.cup.z - p.z) }
        let c = H.closestPath(p.x, p.z), carry = suggestedClub(H, ball).planCarry
        let q = H.point(at: min(H.length, max(0, c.t) + carry))
        return Trig.atan2(q.x - p.x, q.z - p.z)
    }

    /// Is (x, z) a fair place to drop a ball?
    public static func isSafe(_ H: Hole, _ x: Double, _ z: Double) -> Bool {
        if H.theme.kind == .platform {
            return H.top(x, z, groundOnly: true) != nil && !H.boxes.contains { !$0.ground && hyp(x - $0.x, z - $0.z) < $0.hx + $0.hz + 1 }
        }
        let h = H.height(x, z)
        if h < H.lostBelow + 5 { return false }
        if let sea = H.theme.sea, h < sea + 0.3 { return false }
        if H.ponds.contains(where: { hyp(x - $0.x, z - $0.z) < $0.r + 4 }) { return false }
        if H.bands.contains(where: { abs((x - $0.x) * $0.tx + (z - $0.z) * $0.tz) < $0.halfWidth + 4 }) { return false }
        return !H.boxes.contains { hyp(x - $0.x, z - $0.z) < $0.hx + $0.hz + 1 } && !H.cylinders.contains { hyp(x - $0.x, z - $0.z) < $0.r + 1.5 }
    }

    /// Penalty drop near where the ball left play, walking back toward the last spot until safe.
    public static func drop(_ H: Hole, _ ball: inout Ball, lastRest: Vec3) {
        let c = H.closestPath(ball.position.x, ball.position.z)
        let lastT = H.closestPath(lastRest.x, lastRest.z).t
        var t = clamp(c.t, 0, H.length - H.greenRadius - 3)
        let p0 = H.point(at: t)
        let fw = H.fairwayHalfWidth
        let lat = clamp((ball.position.x - p0.x) * -p0.tz + (ball.position.z - p0.z) * p0.tx, -(fw - 3), fw - 3)
        var k = 0
        while k < 120 && t >= min(lastT, 0) - 1 {
            let p = H.point(at: max(0, t))
            for off in [lat, lat * 0.5, 0] {
                let x = p.x - p.tz * off, z = p.z + p.tx * off
                if isSafe(H, x, z) {
                    let ground = H.theme.kind == .platform ? H.top(x, z, groundOnly: true)! : H.height(x, z)
                    ball.position = Vec3(x, ground + R + 0.05, z)
                    return
                }
            }
            k += 1
            t -= 2.5
        }
        ball.position = lastRest
    }
}
