import RealityKit
import UIKit
import DivotCore

/// Owns the RealityKit entities and moves them every frame to match the game:
/// camera, ball, aim dots, predicted arc, landing ring, shot trail and flag.
@MainActor
final class SceneRig {
    let root = Entity()
    let camera = PerspectiveCamera()
    let sun = DirectionalLight()
    private var world: Entity?
    private var pole: Entity?
    private var flag: Entity?
    private var builtVersion = -1

    private let ball: ModelEntity
    private let stripe: ModelEntity
    private var appliedStyle: BallStyle?
    private let ballRing: ModelEntity
    private let landRing: ModelEntity
    private var dots: [ModelEntity] = []
    private let arrow: ModelEntity
    private var arcBeads: [ModelEntity] = []
    private var trailBeads: [ModelEntity] = []

    private var camPos = SIMD3<Double>(0, 60, -80)
    private var camLook = SIMD3<Double>(0, 0, 0)
    private var lastBall = SIMD2<Double>(0, 0)
    private var pinUp = 0.0
    private var clubDistKey = ""
    private var clubDist = 0.0
    private var arcKey = ""
    private var arcDist = 0.0

    private static let beadCount = 36
    private static let trailCount = 60

    init() {
        camera.camera.fieldOfViewInDegrees = 55
        camera.camera.near = 0.3
        camera.camera.far = 6000
        root.addChild(camera)

        sun.light.intensity = 4200
        sun.light.color = UIColor(hex: "#fff2dd")
        sun.shadow = DirectionalLightComponent.Shadow(maximumDistance: 90, depthBias: 2)
        root.addChild(sun)

        ball = ModelEntity(mesh: .generateSphere(radius: 0.45), materials: [SimpleMaterial(color: .white, roughness: 0.6, isMetallic: false)])
        stripe = ModelEntity(mesh: .generateCylinder(height: 0.2, radius: 0.455), materials: [WorldBuilder.matte("#ff4d4d")])
        stripe.orientation = simd_quatf(angle: .pi / 2, axis: [1, 0, 0])
        ball.addChild(stripe)
        ball.addChild(WorldBuilder.hull(.generateSphere(radius: 0.45), scale: 0.53 / 0.45))
        root.addChild(ball)

        ballRing = ModelEntity(mesh: WorldBuilder.ringMesh(inner: 0.8, outer: 1.1, segments: 28), materials: [WorldBuilder.bright(UIColor(hex: "#ffd23f"))])
        root.addChild(ballRing)

        landRing = ModelEntity(mesh: WorldBuilder.ringMesh(inner: 1.3, outer: 2.0), materials: [WorldBuilder.bright(UIColor(hex: "#ffd23f"))])
        let landOutline = ModelEntity(mesh: WorldBuilder.ringMesh(inner: 2.0, outer: 2.6), materials: [WorldBuilder.bright(UIColor(hex: "#22163a"))])
        landRing.addChild(landOutline)
        landRing.isEnabled = false
        root.addChild(landRing)

        let dotMesh = MeshResource.generateSphere(radius: 0.3)
        for _ in 0..<10 {
            let d = ModelEntity(mesh: dotMesh, materials: [WorldBuilder.bright(.white)])
            d.scale = [1, 0.5, 1]
            d.isEnabled = false
            root.addChild(d)
            dots.append(d)
        }
        arrow = ModelEntity(mesh: .generateCone(height: 1.8, radius: 0.8), materials: [WorldBuilder.bright(.white)])
        arrow.isEnabled = false
        root.addChild(arrow)

        let beadMesh = MeshResource.generateSphere(radius: 0.28)
        let beadMat = WorldBuilder.bright(UIColor(hex: "#ffd23f"))
        for _ in 0..<Self.beadCount {
            let b = ModelEntity(mesh: beadMesh, materials: [beadMat])
            b.isEnabled = false
            root.addChild(b)
            arcBeads.append(b)
        }
        let trailMesh = MeshResource.generateSphere(radius: 0.18)
        let trailMat = WorldBuilder.bright(.white)
        for _ in 0..<Self.trailCount {
            let b = ModelEntity(mesh: trailMesh, materials: [trailMat])
            b.isEnabled = false
            root.addChild(b)
            trailBeads.append(b)
        }
    }

    // MARK: per frame

    func update(_ g: Game, dt rawDt: Double) {
        let dt = min(0.05, rawDt)
        let H = g.hole
        if builtVersion != g.holeVersion { rebuild(g) }
        if appliedStyle != g.ballStyle {
            appliedStyle = g.ballStyle
            let c = g.ballStyle.colors
            ball.model?.materials = [SimpleMaterial(color: UIColor(hex: c.body), roughness: 0.6, isMetallic: false)]
            stripe.model?.materials = [WorldBuilder.matte(c.stripe)]
        }

        // Ball.
        let b = g.ballDraw
        ball.isEnabled = g.ballVisible
        ball.position = f3(b.x, b.y + 0.1, b.z)
        let dx = b.x - lastBall.x, dz = b.z - lastBall.y, d = hypot(dx, dz)
        if d > 1e-4 && d < 20 {
            let axis = simd_normalize(SIMD3<Float>(Float(dz / d), 0, Float(-dx / d)))
            ball.orientation = simd_quatf(angle: Float(d / 0.45), axis: axis) * ball.orientation
        }
        lastBall = [b.x, b.z]

        updateCamera(g, H, dt: dt)

        let aiming = g.phase == .aiming && !g.overview && g.introT <= 0
        ballRing.isEnabled = g.phase == .aiming && !g.isDragging
        ballRing.position = f3(b.x, b.y - Ball.radius + 0.08, b.z)
        ballRing.scale = SIMD3(repeating: Float(1 + 0.15 * sin(g.time * 5)))

        // Shot trail.
        let tr = g.trail
        let showTrail = tr.count > 3 && !g.isDragging && !g.overview && g.phase != .holing
        let step = max(1, Int((Double(tr.count) / Double(Self.trailCount)).rounded(.up)))
        for (i, bead) in trailBeads.enumerated() {
            let k = i * step
            // Skip beads right next to the camera: up close they look huge and cover the HUD.
            let nearCamera = k < tr.count && simd_distance(SIMD3<Double>(tr[k].x, tr[k].y, tr[k].z), camPos) < 10
            bead.isEnabled = showTrail && k < tr.count && !nearCamera
            if bead.isEnabled { bead.position = f3(tr[k].x, tr[k].y, tr[k].z) }
        }

        // Predicted arc and landing ring (full swings only).
        let p = aiming ? g.aimPower : 0
        let pulling = p > 0
        if pulling && g.club != .putter {
            let key = "\(Int((p * 400).rounded())):\(Int((g.aimYaw * 500).rounded())):\(g.club.rawValue)"
            if key != arcKey {
                arcKey = key
                let arc = predictArc(g, power: p)
                let pts = arc.points
                for (i, bead) in arcBeads.enumerated() {
                    let k = pts.isEmpty ? 0 : min(pts.count - 1, Int(Double(i) / Double(Self.beadCount - 1) * Double(pts.count - 1)))
                    bead.isEnabled = !pts.isEmpty
                    if !pts.isEmpty { bead.position = f3(pts[k].x, pts[k].y, pts[k].z) }
                }
                if let land = arc.land {
                    landRing.isEnabled = true
                    landRing.position = f3(land.x, land.y + 0.2, land.z)
                    arcDist = hypot(land.x - b.x, land.z - b.z)
                } else {
                    landRing.isEnabled = false
                    arcDist = 0
                }
            }
            landRing.scale = SIMD3(repeating: Float((1.2 + arcDist / 35) * (1 + 0.12 * sin(g.time * 6))))
        } else {
            arcKey = ""
            arcDist = 0
            landRing.isEnabled = false
            arcBeads.forEach { $0.isEnabled = false }
        }

        // Aim dots and arrow.
        if aiming {
            let fx = sin(g.aimYaw), fz = cos(g.aimYaw)
            let st: Double
            if g.club == .putter {
                st = pulling ? max(0.6, Double(g.powerYards) / Double(dots.count + 1)) : 1.1
            } else {
                st = pulling && arcDist > 0 ? arcDist / Double(dots.count + 1) : 2.6
            }
            for (i, dot) in dots.enumerated() {
                let s = 1.8 + Double(i) * st, x = b.x + fx * s, z = b.z + fz * s
                dot.isEnabled = true
                dot.position = f3(x, groundY(g, x, z) + 0.15, z)
            }
            let s = 1.8 + Double(dots.count) * st, ax = b.x + fx * s, az = b.z + fz * s
            arrow.isEnabled = !(pulling && g.club != .putter)
            arrow.position = f3(ax, groundY(g, ax, az) + 0.25, az)
            // Cone points up (+y); tip it forward along the aim direction and flatten it.
            arrow.orientation = simd_quatf(angle: Float(g.aimYaw), axis: [0, 1, 0]) * simd_quatf(angle: .pi / 2, axis: [1, 0, 0])
            arrow.scale = [1, 1, 0.35]
        } else {
            dots.forEach { $0.isEnabled = false }
            arrow.isEnabled = false
        }

        // Flag pops up when the ball is close, like a caddie pulling the pin.
        if let pole, let flag {
            let near = hypot(b.x - H.cup.x, b.z - H.cup.z) < 9 || g.phase == .holing
            pinUp += ((near ? 1 : 0) - pinUp) * min(1, dt * (near ? 5 : 3))
            let e = pinUp * pinUp * (3 - 2 * pinUp), lift = e * 7.5
            pole.position.y = Float(H.cup.y + 4.5 + lift)
            flag.position.y = Float(H.cup.y + 9 + lift)
            flag.scale.x = Float(1 + 0.08 * sin(g.time * 7))
        }

        // Keep the sun's shadow area centred on the ball.
        sun.look(at: f3(b.x, b.y, b.z), from: f3(b.x + 40, b.y + 90, b.z + 25), relativeTo: nil)
    }

    private func rebuild(_ g: Game) {
        world?.removeFromParent()
        let built = WorldBuilder.build(g.hole)
        world = built.world
        pole = built.pole
        flag = built.flag
        root.addChild(built.world)
        builtVersion = g.holeVersion
        pinUp = 0
        let o = overviewPose(g.hole)
        camPos = o.pos
        camLook = o.look
        lastBall = [g.ballDraw.x, g.ballDraw.z]
        clubDistKey = ""
    }

    // MARK: camera (same rules as the web game)

    private func overviewPose(_ H: Hole) -> (pos: SIMD3<Double>, look: SIMD3<Double>) {
        let L = hypot(H.cup.x, H.cup.z), D = WorldBuilder.dir(H.tee, H.cup)
        let mx = H.cup.x * 0.5, mz = H.cup.z * 0.5
        let by = H.theme.kind == .platform ? 0 : (H.tee.y + H.cup.y) / 2
        let hgt = L * 0.62 + 25, bk = L * 0.85   // portrait phone
        return ([mx - D.x * bk, by + hgt, mz - D.z * bk], [mx + D.x * L * 0.12, by, mz + D.z * L * 0.12])
    }

    private func updateCamera(_ g: Game, _ H: Hole, dt: Double) {
        let b = g.ballDraw
        var V: SIMD3<Double>, VL: SIMD3<Double>, k: Double
        if g.overview || g.introT > 1.3 {
            let o = overviewPose(H)
            V = o.pos; VL = o.look
            k = 1 - pow(0.15, dt)
        } else if g.phase == .flying {
            let v = g.ball.velocity, hv = hypot(v.x, v.z)
            let fx = hv > 3 ? v.x / hv : sin(g.aimYaw), fz = hv > 3 ? v.z / hv : cos(g.aimYaw)
            V = [b.x - fx * 13, b.y + 5.5, b.z - fz * 13]
            VL = [b.x + fx * 4, b.y, b.z + fz * 4]
            k = 1 - pow(0.04, dt)
        } else {
            let fx = sin(g.aimYaw), fz = cos(g.aimYaw)
            if g.club == .putter {
                V = [b.x - fx * 11, b.y + 6.5, b.z - fz * 11]
                VL = [b.x + fx * 5, b.y - 2.2, b.z + fz * 5]
            } else {
                // A little further back and looking a little nearer than the web game, so the ball sits
                // higher on screen, clear of the club rack.
                let D = clubDistance(g), back = 15 + D * 0.04, h = 8.5 + D * 0.03, L = max(8, (h / 0.231 - back) * 0.55)
                V = [b.x - fx * back, b.y + h, b.z - fz * back]
                VL = [b.x + fx * L, b.y, b.z + fz * L]
            }
            k = 1 - pow(0.003, dt)
        }
        if H.theme.kind == .terrain && !g.overview {
            let gh = H.height(V.x, V.z) + 1.5
            if V.y < gh { V.y = gh }
        }
        camPos += (V - camPos) * k
        camLook += (VL - camLook) * k
        camera.look(at: f3(camLook.x, camLook.y, camLook.z), from: f3(camPos.x, camPos.y, camPos.z), relativeTo: nil)
    }

    private func clubDistance(_ g: Game) -> Double {
        let key = "\(g.club.rawValue)\(g.ball.lie.rawValue)\(g.hole.gravity)"
        if key != clubDistKey {
            clubDistKey = key
            clubDist = Double(Shots.estimate(g.hole, g.ball, club: g.club, power: 1).yards)
        }
        return clubDist
    }

    // MARK: aim helpers

    private func landY(_ H: Hole, _ x: Double, _ z: Double) -> Double {
        let th = H.theme
        var y = th.kind == .terrain ? H.height(x, z) : (th.floorY ?? -50)
        if let t = H.top(x, z), t > y { y = t }
        if let sea = th.sea, y < sea { y = sea }
        return y
    }

    private func groundY(_ g: Game, _ x: Double, _ z: Double) -> Double {
        let H = g.hole
        if H.theme.kind == .terrain { return H.height(x, z) }
        return H.top(x, z) ?? (g.ball.position.y - Ball.radius)
    }

    /// Where a full swing would land with no wind or bounces (the yellow arc).
    private func predictArc(_ g: Game, power: Double) -> (points: [Vec3], land: Vec3?) {
        let H = g.hole, ball = g.ball, R = Ball.radius
        let v = Shots.launchVelocity(H, ball, club: g.club, power: power, yaw: g.aimYaw)
        let G = H.gravity, dt = 0.04
        var x = ball.position.x, y = ball.position.y, z = ball.position.z, vy = v.y
        var pts = [Vec3(x, y, z)]
        for i in 0..<300 {
            let nx = x + v.x * dt, nz = z + v.z * dt, ny = y + vy * dt - G * dt * dt / 2
            vy -= G * dt
            let gy = landY(H, nx, nz) + R
            if i > 2 && ny <= gy {
                let above = y - landY(H, x, z) - R
                let f = above / max(1e-4, above - (ny - gy))
                x += (nx - x) * min(max(f, 0), 1)
                z += (nz - z) * min(max(f, 0), 1)
                let ly = landY(H, x, z)
                pts.append(Vec3(x, ly + R, z))
                return (pts, Vec3(x, ly, z))
            }
            x = nx; y = ny; z = nz
            pts.append(Vec3(x, y, z))
        }
        return (pts, nil)
    }

    private func f3(_ x: Double, _ y: Double, _ z: Double) -> SIMD3<Float> { SIMD3(Float(x), Float(y), Float(z)) }
}
