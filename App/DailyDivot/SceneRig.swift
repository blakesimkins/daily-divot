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
    /// Worlds worked out off the main thread (`WorldBuilder.prepare`), newest last; holes still being
    /// worked out; and upcoming holes already asked for.
    private var preps: [WorldBuilder.Prep] = []
    private var preparing: [Hole] = []
    private var prefetched: [(course: Course, index: Int)] = []

    private let ball: ModelEntity
    private let stripe: ModelEntity
    private var appliedDesign: BallDesign?
    private let ballRing: ModelEntity
    private let landRing: ModelEntity
    private var dots: [ModelEntity] = []
    private let arrow: ModelEntity
    private let arcTube = ModelEntity()
    private let arcDown = ModelEntity()
    private let arcEdge = ModelEntity()
    private var rollDots: [ModelEntity] = []
    /// Slope grid and downhill dots around the cup while putting.
    private let greenGrid = GreenGrid()
    private var teeLift = 0.0
    private let stopDot: ModelEntity
    private let landMark = Entity()
    private let ballShadow: ModelEntity
    /// Hole-out light show: a beam straight up out of the cup that bursts into sparks.
    private let beam = Entity()
    private let beamCore: ModelEntity
    private let beamGlow: ModelEntity
    private var sparks: [(e: ModelEntity, v: SIMD3<Float>)] = []
    /// Splash / sand spray: a pool of little blobs thrown up from where the ball went in.
    private var puffBits: [ModelEntity] = []
    private var puffMats: [Game.Puff.Kind: [RealityKit.Material]] = [:]
    private var puffID: UUID?
    private let splashRing: ModelEntity
    private var trailBeads: [ModelEntity] = []
    /// Friends' balls in a challenge, each with their name floating above it.
    private var rivalBalls: [(ball: ModelEntity, label: Entity)] = []
    private var rivalKey = ""
    private var shells: [Entity] = []
    private var props: [(entity: Entity, x: Double, z: Double, r: Double, fade: Double)] = []
    private var arcPoints: [Vec3] = []
    private var arcLand: Vec3?
    private var ribbonCam = SIMD3<Double>.zero
    private var arcShown = false
    private var arcReveal = 1.0
    /// The ball is drawn at this fraction of its physics size.
    private static let ballLook = 0.62
    /// How far the drawn arc leans over to the side, so its height shows from straight behind.


    private var camPos = SIMD3<Double>(0, 60, -80)
    private var camLook = SIMD3<Double>(0, 0, 0)
    private var lastBall = SIMD2<Double>(0, 0)
    private var pinUp = 0.0
    private var clubDistKey = ""
    private var clubDist = 0.0
    private var arcKey = ""
    private var arcDist = 0.0

    private static let trailCount = 60

    init() {
        camera.camera.fieldOfViewInDegrees = 60
        camera.camera.near = 0.3
        camera.camera.far = 6000
        root.addChild(camera)

        sun.light.intensity = 4200
        sun.light.color = UIColor(hex: "#fff2dd")
        sun.shadow = DirectionalLightComponent.Shadow(maximumDistance: 90, depthBias: 2)
        root.addChild(sun)
        root.addChild(greenGrid.root)

        ball = ModelEntity(mesh: BallTexture.mesh(radius: 0.45), materials: [SimpleMaterial(color: .white, roughness: 0.6, isMetallic: false)])
        stripe = ModelEntity(mesh: .generateCylinder(height: 0.07, radius: 0.452), materials: [WorldBuilder.matte("#ff4d4d")])
        stripe.orientation = simd_quatf(angle: .pi / 2, axis: [1, 0, 0])
        ball.addChild(stripe)
        ball.components.set(DynamicLightShadowComponent(castsShadow: false))
        root.addChild(ball)

        ballRing = ModelEntity(mesh: WorldBuilder.ringMesh(inner: 0.8, outer: 1.1, segments: 28), materials: [WorldBuilder.bright(UIColor(hex: "#ffd23f"))])
        root.addChild(ballRing)

        // The landing spot: a plain, soft white mark on the grass. No rings, no outline.
        var markMat = UnlitMaterial(applyPostProcessToneMap: false)
        markMat.color = .init(tint: .white)
        markMat.blending = .transparent(opacity: .init(floatLiteral: 0.75))
        landRing = ModelEntity(mesh: WorldBuilder.ringMesh(inner: 0, outer: 1.6, segments: 40), materials: [markMat])
        landRing.isEnabled = false
        root.addChild(landRing)

        // Putting line: short flat dashes laid on the green (each is a thin box along +z).
        var dashMat = UnlitMaterial(applyPostProcessToneMap: false)
        dashMat.color = .init(tint: .white)
        dashMat.blending = .transparent(opacity: .init(floatLiteral: 0.7))
        let dashMesh = MeshResource.generateBox(width: 0.16, height: 0.02, depth: 0.55)
        for _ in 0..<40 {
            let d = ModelEntity(mesh: dashMesh, materials: [dashMat])
            d.isEnabled = false
            root.addChild(d)
            dots.append(d)
        }
        arrow = ModelEntity(mesh: .generateCone(height: 1.8, radius: 0.8), materials: [WorldBuilder.bright(.white)])
        arrow.isEnabled = false
        root.addChild(arrow)

        // The flight arc: a flat, see-through white ribbon that always faces the camera, with thin
        // ink edges. Rebuilt when the aim or the camera moves.
        var tubeMat = UnlitMaterial(applyPostProcessToneMap: false)
        tubeMat.color = .init(tint: .white)
        tubeMat.blending = .transparent(opacity: .init(floatLiteral: 0.4))
        var edgeMat = UnlitMaterial(applyPostProcessToneMap: false)
        edgeMat.color = .init(tint: UIColor(hex: SurfaceColor.ink))
        edgeMat.blending = .transparent(opacity: .init(floatLiteral: 0.18))
        edgeMat.faceCulling = .none
        tubeMat.faceCulling = .none
        arcTube.model = ModelComponent(mesh: .generateSphere(radius: 0.01), materials: [tubeMat])
        arcEdge.model = ModelComponent(mesh: .generateSphere(radius: 0.01), materials: [edgeMat])
        arcTube.isEnabled = false
        arcEdge.isEnabled = false
        root.addChild(arcEdge)
        root.addChild(arcTube)
        // The arc's shadow: a faint line on the grass under the flight, the true direction.
        var downMat = UnlitMaterial(applyPostProcessToneMap: false)
        downMat.color = .init(tint: UIColor(hex: SurfaceColor.ink))
        downMat.blending = .transparent(opacity: .init(floatLiteral: 0.22))
        downMat.faceCulling = .none
        arcDown.model = ModelComponent(mesh: .generateSphere(radius: 0.01), materials: [downMat])
        arcDown.isEnabled = false
        root.addChild(arcDown)
        // Roll-out: small dots on the grass from the landing ring to where the ball should stop.
        let rollMesh = MeshResource.generateSphere(radius: 0.22)
        for _ in 0..<6 {
            let d = ModelEntity(mesh: rollMesh, materials: [WorldBuilder.bright(.white)])
            d.scale = [1, 0.5, 1]
            d.isEnabled = false
            root.addChild(d)
            rollDots.append(d)
        }
        stopDot = ModelEntity(mesh: .generateSphere(radius: 0.5), materials: [WorldBuilder.bright(.white)])
        stopDot.addChild(WorldBuilder.hull(.generateSphere(radius: 0.5), scale: 1.35))
        stopDot.scale = [1, 0.6, 1]
        stopDot.isEnabled = false
        root.addChild(stopDot)
        // A small white dot hovering over the landing ring, so the spot still shows when the
        // ring itself sits behind a rise.
        let markMesh = MeshResource.generateSphere(radius: 0.5)
        landMark.addChild(ModelEntity(mesh: markMesh, materials: [WorldBuilder.bright(.white)]))
        landMark.addChild(WorldBuilder.hull(markMesh, scale: 1.3))
        landMark.isEnabled = false
        root.addChild(landMark)
        // A small soft dark spot under the ball, so a white ball still reads on snow and ice.
        var shMat = UnlitMaterial(applyPostProcessToneMap: false)
        shMat.color = .init(tint: UIColor(hex: SurfaceColor.ink))
        shMat.blending = .transparent(opacity: .init(floatLiteral: 0.35))
        ballShadow = ModelEntity(mesh: WorldBuilder.ringMesh(inner: 0, outer: 0.42, segments: 24), materials: [shMat])
        root.addChild(ballShadow)

        beamCore = ModelEntity(mesh: .generateCylinder(height: 1, radius: 0.22), materials: [WorldBuilder.bright(.white)])
        var glow = UnlitMaterial(applyPostProcessToneMap: false)
        glow.color = .init(tint: UIColor(hex: "#ffd23f"))
        glow.blending = .transparent(opacity: .init(floatLiteral: 0.45))
        beamGlow = ModelEntity(mesh: .generateCylinder(height: 1, radius: 0.75), materials: [glow])
        beam.addChild(beamGlow)
        beam.addChild(beamCore)
        let sparkColors = ["#ffd23f", "#ff4f6e", "#4fc3f7", "#78db6a", "#ffffff", "#c39bff"]
        let sparkMesh = MeshResource.generateSphere(radius: 0.45)
        for i in 0..<36 {
            let e = ModelEntity(mesh: sparkMesh, materials: [WorldBuilder.bright(UIColor(hex: sparkColors[i % sparkColors.count]))])
            // Evenly spread directions, slightly upward.
            let y = 1 - 2 * (Float(i) + 0.5) / 36, r = (1 - y * y).squareRoot(), a = Float(i) * 2.39996
            let v = SIMD3<Float>(r * cos(a), y * 0.8 + 0.35, r * sin(a)) * (11 + Float(i % 5) * 1.6)
            sparks.append((e, v))
            beam.addChild(e)
        }
        beam.isEnabled = false
        root.addChild(beam)

        let colors: [Game.Puff.Kind: [String]] = [.water: ["#ffffff", "#cfefff", "#8fd3ff"],
                                                  .sand: ["#ffe399", "#f1cf7e", "#fff1c4"],
                                                  .lava: ["#ff7a1a", "#ffd23f", "#ff4f2e"]]
        for (k, hexes) in colors { puffMats[k] = hexes.map { WorldBuilder.bright(UIColor(hex: $0)) } }
        var ringMat = UnlitMaterial(applyPostProcessToneMap: false)
        ringMat.color = .init(tint: .white)
        ringMat.blending = .transparent(opacity: .init(floatLiteral: 0.85))
        splashRing = ModelEntity(mesh: WorldBuilder.ringMesh(inner: 0.8, outer: 1.0, segments: 40), materials: [ringMat])
        splashRing.isEnabled = false
        root.addChild(splashRing)
        let bitMesh = MeshResource.generateSphere(radius: 0.28)
        for _ in 0..<44 {
            let e = ModelEntity(mesh: bitMesh, materials: [WorldBuilder.bright(.white)])
            e.isEnabled = false
            root.addChild(e)
            puffBits.append(e)
        }
        let trailMesh = MeshResource.generateSphere(radius: 0.18)
        let trailMat = WorldBuilder.bright(.white)
        for _ in 0..<Self.trailCount {
            let b = ModelEntity(mesh: trailMesh, materials: [trailMat])
            b.isEnabled = false
            root.addChild(b)
            trailBeads.append(b)
        }
        // Wind streaks: faint white dashes that drift across the view with the wind.
        let gustMesh = MeshResource.generateBox(width: 2.2, height: 0.07, depth: 0.07)
        for _ in 0..<Self.gustCount {
            let e = ModelEntity(mesh: gustMesh, materials: [WorldBuilder.bright(.white)])
            e.isEnabled = false
            root.addChild(e)
            gusts.append((e, .zero, 99, 1))
        }
    }

    // MARK: rain

    private static let dropCount = 260
    private var drops: [(e: ModelEntity, p: SIMD3<Double>)] = []

    /// Rain on practice holes set to rain: thin streaks falling round the camera, leaning with the wind.
    private func updateRain(_ g: Game, _ H: Hole, dt: Double) {
        if drops.isEmpty {
            var m = UnlitMaterial(applyPostProcessToneMap: false)
            m.color = .init(tint: UIColor(white: 0.92, alpha: 1))
            m.blending = .transparent(opacity: .init(floatLiteral: 0.6))
            let mesh = MeshResource.generateBox(width: 0.045, height: 2.2, depth: 0.045)
            for _ in 0..<Self.dropCount {
                let e = ModelEntity(mesh: mesh, materials: [m])
                e.isEnabled = false
                root.addChild(e)
                drops.append((e, [0, -999, 0]))
            }
        }
        let on = H.conditions.rain
        let fall = 38.0, lean = 0.6
        for i in drops.indices {
            var d = drops[i]
            guard on else { d.e.isEnabled = false; drops[i] = d; continue }
            d.p.y -= fall * dt
            d.p.x += H.wind.x * lean * dt; d.p.z += H.wind.z * lean * dt
            let far = hypot(d.p.x - camPos.x, d.p.z - camPos.z) > 34
            if d.p.y < groundY(g, d.p.x, d.p.z) || far {
                let a = rand() * 2 * .pi, r = 6 + sqrt(rand()) * 24
                let x = camPos.x + sin(a) * r, z = camPos.z + cos(a) * r
                d.p = [x, camPos.y + 4 + rand() * 14, z]
            }
            d.e.isEnabled = true
            d.e.position = f3(d.p.x, d.p.y, d.p.z)
            drops[i] = d
        }
    }

    // MARK: wind you can see

    private static let gustCount = 16
    private var gusts: [(e: ModelEntity, p: SIMD3<Double>, age: Double, life: Double)] = []
    private var gustSeed: UInt64 = 0x9E3779B97F4A7C15

    private func rand() -> Double {
        gustSeed = gustSeed &* 6364136223846793005 &+ 1442695040888963407
        return Double(gustSeed >> 11) / Double(1 << 53)
    }

    /// Streaks blow past around where you're looking: more, longer and faster the stronger the wind.
    /// Drawing only: the wind itself (DivotCore Hole.wind) is unchanged.
    private func updateGusts(_ g: Game, _ H: Hole, ball b: Vec3, dt: Double) {
        let s = hypot(H.wind.x, H.wind.z)
        let show = s > 0.3 && (g.phase == .aiming || g.phase == .flying)
        let active = show ? min(Self.gustCount, 3 + Int(s * 3.5)) : 0
        guard s > 0.3 else { gusts.forEach { $0.e.isEnabled = false }; return }
        let wx = H.wind.x / s, wz = H.wind.z / s
        // Centre: a little past the ball, towards where the camera looks.
        let fx = b.x - camPos.x, fz = b.z - camPos.z, fl = max(1e-6, hypot(fx, fz))
        let cx = b.x + fx / fl * 14, cz = b.z + fz / fl * 14
        let speed = 7 + s * 5
        let yaw = Float(atan2(wx, wz) - .pi / 2)
        for i in gusts.indices {
            var q = gusts[i]
            q.age += dt
            if q.age > q.life {
                guard i < active else { q.e.isEnabled = false; gusts[i] = q; continue }
                // Respawn on the upwind side so it drifts across the view.
                let side = (rand() - 0.5) * 36, back = -14 + rand() * 18
                let x = cx + wx * back - wz * side, z = cz + wz * back + wx * side
                q.p = [x, groundY(g, x, z) + 1.5 + rand() * 6, z]
                q.age = 0
                q.life = 1.1 + rand() * 0.9
            }
            q.p.x += wx * speed * dt; q.p.z += wz * speed * dt
            let fade = sin(Double.pi * min(1, q.age / q.life))
            q.e.isEnabled = true
            q.e.position = f3(q.p.x, q.p.y, q.p.z)
            q.e.orientation = simd_quatf(angle: yaw, axis: [0, 1, 0])
            q.e.scale = [Float(0.6 + min(1.6, s * 0.35)), 1, 1]
            q.e.components.set(OpacityComponent(opacity: Float(0.5 * fade)))
            gusts[i] = q
        }
    }

    // MARK: per frame

    func update(_ g: Game, dt rawDt: Double) {
        let dt = min(0.05, rawDt)
        let H = g.hole
        if builtVersion != g.holeVersion {
            // A new hole: put its world together from data worked out off the main thread. Until that's
            // ready (a fraction of a second, and usually already done while the hole card was up) the
            // scene keeps its last frame, rather than the whole app stalling while it's worked out.
            guard let prep = preps.last(where: { $0.hole === H }) else {
                prepare(H)
                return
            }
            rebuild(g, prep)
        }
        // While the hole card is up, get the next hole ready.
        if g.phase == .holeCard && g.holeIndex + 1 < g.course.pars.count { prefetch(g.course, g.holeIndex + 1) }
        if appliedDesign != g.ballDesign {
            appliedDesign = g.ballDesign
            ball.model?.materials = [BallTexture.material(g.ballDesign)]
            stripe.isEnabled = false   // patterns are painted on the ball now
        }

        // Ball.
        let b = g.ballDraw
        ball.isEnabled = g.ballVisible
        // Drawn a bit smaller than the physics ball, resting on the same ground point.
        ball.scale = SIMD3(repeating: Float(Self.ballLook))
        // Sitting on the tee peg before the first shot (drawing only; physics starts from the ground).
        let H0 = g.hole
        let onTee = g.strokes == 0 && g.phase == .aiming && hypot(b.x - H0.tee.x, b.z - H0.tee.z) < 0.5
        teeLift += ((onTee ? 0.27 : 0) - teeLift) * min(1, dt * 12)
        ball.position = f3(b.x, b.y - Ball.radius * (1 - Self.ballLook) + 0.06 + teeLift, b.z)
        let dx = b.x - lastBall.x, dz = b.z - lastBall.y, d = hypot(dx, dz)
        if d > 1e-4 && d < 20 {
            let axis = simd_normalize(SIMD3<Float>(Float(dz / d), 0, Float(-dx / d)))
            ball.orientation = simd_quatf(angle: Float(d / 0.45), axis: axis) * ball.orientation
        }
        lastBall = [b.x, b.z]
        // While you line up, the ball turns so your drawing faces you (like setting the logo on the tee).
        if g.phase == .aiming, d < 1e-4, let f = g.ballDesign.front, f.count == 3, g.ballDesign.paint != nil {
            let face = simd_normalize(SIMD3<Float>(Float(-sin(g.aimYaw)), 0.35, Float(-cos(g.aimYaw))))
            let want = simd_quatf(from: simd_normalize(SIMD3<Float>(f[0], f[1], f[2])), to: face)
            ball.orientation = simd_slerp(ball.orientation, want, min(1, Float(dt) * 6))
        }

        updateCamera(g, H, dt: dt)
        updateRivals(g)

        let aiming = g.phase == .aiming && !g.overview && g.introT <= 0 && g.watching == nil
        ballRing.isEnabled = false   // kept simple: just the ball
        let sy = groundY(g, b.x, b.z)
        ballShadow.isEnabled = g.ballVisible && b.y - sy < 12 && g.phase != .holing
        ballShadow.position = f3(b.x, sy + 0.05, b.z)
        ballShadow.scale = SIMD3(repeating: Float(max(0.4, 1 - (b.y - sy) / 14)))
        ballRing.position = f3(b.x, b.y - Ball.radius + 0.08, b.z)
        ballRing.scale = SIMD3(repeating: Float((1 + 0.12 * sin(g.time * 5)) * 0.58))

        // Shot trail.
        let tr = g.trail
        // Only while the ball is moving, so the last shot's dots never mix with the aim.
        let showTrail = tr.count > 3 && g.phase == .flying && !g.overview
        let step = max(1, Int((Double(tr.count) / Double(Self.trailCount)).rounded(.up)))
        for (i, bead) in trailBeads.enumerated() {
            let k = i * step
            // Skip beads right next to the camera: up close they look huge and cover the HUD.
            let nearCamera = k < tr.count && simd_distance(SIMD3<Double>(tr[k].x, tr[k].y, tr[k].z), camPos) < 10
            bead.isEnabled = false && showTrail && k < tr.count && !nearCamera   // no trail: the ball flies alone
            if bead.isEnabled { bead.position = f3(tr[k].x, tr[k].y, tr[k].z) }
        }

        // Predicted flight (full swings only): shown at full power while you line up, and at your
        // pull while you swing. A solid arc, a landing ring, then dots for the roll-out.
        let p = aiming ? g.aimPower : 0
        let pulling = p > 0
        let showArc = aiming && g.club != .putter
        if showArc {
            let power = pulling ? p : 1
            let key = "\(Int((power * 400).rounded())):\(Int((g.aimYaw * 500).rounded())):\(g.club.rawValue)"
            if !arcShown { arcShown = true; arcReveal = 0 }
            if arcReveal < 1 {
                // Draw the arc out from the ball over a moment, so you see it rise and fall.
                arcReveal = min(1, arcReveal + dt / 0.7)
                ribbonCam = .zero
            }
            if key != arcKey {
                arcKey = key
                let arc = predictArc(g, power: power)
                arcPoints = arc.points
                arcLand = arc.land
                arcDist = arc.land.map { hypot($0.x - b.x, $0.z - b.z) } ?? 0
                ribbonCam = .zero
            }
            // Face the ribbon at the camera; only rebuild when the camera has actually moved.
            if simd_distance(ribbonCam, camPos) > 0.05 {
                ribbonCam = camPos
                // A faint, true arc seen straight down the line, drawn out from the ball as it appears.
                let n = max(2, Int((Double(arcPoints.count) * arcReveal).rounded()))
                let pts = Array(arcPoints.prefix(n))
                // A thin, faint line.
                let half = pts.map { q in min(0.3, 0.06 + simd_distance(SIMD3<Double>(q.x, q.y, q.z), camPos) * 0.0018) }
                if let m = Self.ribbonMesh(pts, half: half, cam: camPos, from: 0, to: 0.62) { arcTube.model?.mesh = m }
                if let m = Self.ribbonMesh(pts, half: half, cam: camPos, from: 0.62, to: 1, edges: true) { arcEdge.model?.mesh = m }
            }
            arcTube.isEnabled = arcPoints.count > 3
            arcEdge.isEnabled = false
            arcDown.isEnabled = false
            if let land = arcLand {
                landRing.isEnabled = true
                // A white ring flat on the grass, lifted a touch so small rises don't cut into it.
                landRing.position = f3(land.x, surfaceY(g, land.x, land.z) + 0.35, land.z)
                landRing.orientation = simd_quatf(angle: 0, axis: [0, 1, 0])
                landRing.scale = SIMD3(repeating: Float(1 + arcDist / 45))
                let ms = 0.5 + arcDist * 0.009
                landMark.isEnabled = false
                landMark.scale = SIMD3(repeating: Float(ms))
                landMark.position = f3(land.x, surfaceY(g, land.x, land.z) + 1.2 + ms * 1.2 + 0.25 * sin(g.time * 3), land.z)
                // Roll-out estimate: the driver runs out most, the high iron shot hardly at all.
                let roll = arcDist * [0.3, 0.18, 0.06, 0][g.club.rawValue]
                let fx = sin(g.aimYaw), fz = cos(g.aimYaw)
                for (i, dot) in rollDots.enumerated() {
                    let s = 2.5 + (roll - 2.5) * Double(i + 1) / Double(rollDots.count + 1)
                    let x = land.x + fx * s, z = land.z + fz * s
                    dot.isEnabled = false
                    dot.position = f3(x, groundY(g, x, z) + 0.15, z)
                    dot.scale = SIMD3(Float(1 + arcDist / 40), Float(0.5), Float(1 + arcDist / 40))
                }
                let sx = land.x + fx * roll, sz = land.z + fz * roll
                stopDot.isEnabled = false
                stopDot.position = f3(sx, groundY(g, sx, sz) + 0.2, sz)
                let ss = Float(1 + arcDist / 70)
                stopDot.scale = [ss, ss * 0.6, ss]
            } else {
                landRing.isEnabled = false
                landMark.isEnabled = false
                rollDots.forEach { $0.isEnabled = false }
                stopDot.isEnabled = false
            }
        } else {
            arcShown = false
            arcKey = ""
            arcDist = 0
            landRing.isEnabled = false
            landMark.isEnabled = false
            arcTube.isEnabled = false
            arcEdge.isEnabled = false
            arcDown.isEnabled = false
            rollDots.forEach { $0.isEnabled = false }
            stopDot.isEnabled = false
        }

        // Putting: a faint dashed line on the green, like the full-shot arc but laid on the ground.
        // While you pull it follows the real roll, bending with the slope, and fades out before the end
        // so the last few feet are still yours to judge.
        arrow.isEnabled = false
        greenGrid.update(show: aiming && g.club == .putter, dt: dt)
        if aiming && g.club == .putter {
            let path = puttPath(g)
            var used = 0
            if path.count > 1 {
                // Walk the path and drop a dash every 0.95 units.
                var total = 0.0
                for i in 1..<path.count { total += hypot(path[i].x - path[i - 1].x, path[i].z - path[i - 1].z) }
                let shown = pulling ? total * 0.7 : total
                var next = 1.0, run = 0.0
                for i in 1..<path.count where used < dots.count {
                    let p0 = path[i - 1], p1 = path[i]
                    let seg = hypot(p1.x - p0.x, p1.z - p0.z)
                    while next <= run + seg && next <= shown && used < dots.count {
                        let t = seg > 0 ? (next - run) / seg : 0
                        let x = p0.x + (p1.x - p0.x) * t, z = p0.z + (p1.z - p0.z) * t
                        let d = dots[used]
                        d.isEnabled = true
                        d.position = f3(x, groundY(g, x, z) + 0.06, z)
                        d.orientation = simd_quatf(angle: Float(atan2(p1.x - p0.x, p1.z - p0.z)), axis: [0, 1, 0])
                        // Thins out over the last third of what's shown.
                        let fade = min(1, max(0.15, (shown - next) / max(1, shown * 0.35)))
                        d.scale = [Float(fade), 1, Float(0.5 + 0.5 * fade)]
                        used += 1
                        next += 0.95
                    }
                    run += seg
                }
            }
            for d in dots[used...] { d.isEnabled = false }
        } else {
            dots.forEach { $0.isEnabled = false }
        }

        fadeProps(g, ball: b, dt: dt)
        updateGusts(g, H, ball: b, dt: dt)
        updateRain(g, H, dt: dt)
        hideShellsAroundCamera()

        // Flag pops up when the ball is close, like a caddie pulling the pin.
        if let pole, let flag {
            // Also pulled while it stands between the camera and the ball, so it never hides the shot.
            let vx = b.x - camPos.x, vz = b.z - camPos.z, l2 = max(1e-6, vx * vx + vz * vz)
            let t = ((H.cup.x - camPos.x) * vx + (H.cup.z - camPos.z) * vz) / l2
            let px = camPos.x + vx * min(max(t, 0), 1), pz = camPos.z + vz * min(max(t, 0), 1)
            let blocking = t > 0 && t < 1 && hypot(H.cup.x - px, H.cup.z - pz) < 4.5
            // Left in while a shot is still in the air, so the ball can hit it.
            let flying = g.phase == .flying && g.play.ball.airborne
            let near = (hypot(b.x - H.cup.x, b.z - H.cup.z) < 9 && !flying) || g.phase == .holing || blocking
            pinUp += ((near ? 1 : 0) - pinUp) * min(1, dt * (near ? 5 : 3))
            // Pin pulled when the ball is close: it shrinks away into the cup rather than floating.
            let e = 1 - pinUp * pinUp * (3 - 2 * pinUp)
            pole.isEnabled = e > 0.02
            // The flag cloth just disappears early (squashing it made a strange bar over the hole).
            flag.isEnabled = e > 0.75
            pole.scale.y = Float(max(0.01, e))
            pole.position.y = Float(H.cup.y + 4.5 * e)
            flag.position.y = Float(H.cup.y + 9 * e)
            // Flag shows the wind: limp when calm, stretched out and flapping fast when it blows.
            let ws = min(1, hypot(H.wind.x, H.wind.z) / 3.5)
            flag.scale.x = Float((0.7 + 0.35 * ws) * (1 + (0.03 + 0.09 * ws) * sin(g.time * (4 + 10 * ws))))
            flag.scale.y = Float(0.85 + 0.15 * ws)
            // A quick shake after the ball clanks off the pole.
            g.pinWobble = max(0, g.pinWobble - dt * 1.4)
            let shake = Float(g.pinWobble * g.pinWobble * sin(g.time * 38) * 0.12)
            pole.orientation = simd_quatf(angle: shake, axis: [1, 0, 0.4])
            flag.position.z = Float(H.cup.z) + shake * 9 * 0.5
        }

        updateBeam(g, H)
        updatePuff(g)

        // Keep the sun's shadow area centred on the ball.
        sun.look(at: f3(b.x, b.y, b.z), from: f3(b.x + 40, b.y + 90, b.z + 25), relativeTo: nil)
    }

    /// Water: a tall narrow column that falls back. Sand: a low, wide spray. Gone in about a second.
    private func updatePuff(_ g: Game) {
        guard let p = g.puff else { puffBits.forEach { $0.isEnabled = false }; splashRing.isEnabled = false; return }
        let t = Float(g.time - p.t0)
        guard t >= 0 && t < 1.2 else { puffBits.forEach { $0.isEnabled = false }; splashRing.isEnabled = false; return }
        let y0 = Float(p.kind == .sand ? groundY(g, p.x, p.z) : surfaceY(g, p.x, p.z))
        if puffID != p.id {
            puffID = p.id
            var mats = puffMats[p.kind] ?? []
            if p.kind == .sand, let sand = g.hole.theme.bunker {
                // Ash on lava, dust on the moon, snow on the glacier: the bunker's own colour.
                let base = UIColor(hex: SurfaceColor.of(sand))
                mats = [base, base.mixed(with: .white, 0.3), base.mixed(with: .black, 0.12)].map { WorldBuilder.bright($0) }
            }
            for (i, e) in puffBits.enumerated() where !mats.isEmpty { e.model?.materials = [mats[i % mats.count]] }
        }
        let water = p.kind != .sand
        // Water: a ring spreading out on the surface under the column.
        splashRing.isEnabled = water
        if water {
            let k = t / 1.2
            splashRing.position = SIMD3(Float(p.x), y0 + 0.08, Float(p.z))
            splashRing.scale = SIMD3(repeating: 1 + 3.2 * k * (2 - k))
            splashRing.scale.y = 1
            splashRing.isEnabled = k < 0.7
        }
        for (i, e) in puffBits.enumerated() {
            // Fixed spread per blob, so every splash looks lively but the same each time.
            // Water: most blobs form a tight, tall column; the rest spray outward.
            let a = Float(i) * 2.39996, r = Float((i * 37) % 11) / 11
            let column = water && i % 3 != 0
            let out: Float = water ? (column ? 0.35 + 0.5 * r : 2 + 2.5 * r) : 3 + 5 * r
            let up: Float = water ? (column ? 8 + 9 * Float((i * 53) % 13) / 13 : 5 + 4 * r) : 5 + 5 * Float((i * 53) % 13) / 13
            let pos = SIMD3<Float>(Float(p.x) + cos(a) * out * t, y0 + up * t - 9 * t * t, Float(p.z) + sin(a) * out * t)
            e.isEnabled = pos.y > y0 - 0.3
            e.position = pos
            e.scale = SIMD3(repeating: max(0.01, (water ? (column ? 1.7 : 1.1) : 1.3) * (1 - t / 1.3)))
        }
    }

    /// Beam timing (seconds after the ball drops): shoots up 0.3-0.55, bursts at 0.55, gone by 1.5.
    private func updateBeam(_ g: Game, _ H: Hole) {
        let t = Float(g.time - g.holedClock) - 0.3
        guard t > 0 && t < 1.3 && (g.phase == .holing || g.phase == .holeCard) else { beam.isEnabled = false; return }
        beam.isEnabled = true
        beam.position = f3(H.cup.x, H.cup.y, H.cup.z)
        let top: Float = 40, burstY: Float = 15
        let up = min(1, t / 0.25), h = top * up * (2 - up)
        // Thins out to nothing after the burst.
        let thin = t < 0.35 ? 1 : max(0, 1 - (t - 0.35) / 0.6)
        for b in [beamCore, beamGlow] {
            b.scale = [thin, max(0.01, h), thin]
            b.position.y = h / 2
            b.isEnabled = thin > 0.01
        }
        let st = t - 0.25
        for s in sparks {
            s.e.isEnabled = st > 0
            guard st > 0 else { continue }
            let p = SIMD3<Float>(0, burstY, 0) + s.v * st + SIMD3<Float>(0, -9, 0) * st * st
            s.e.position = p
            s.e.scale = SIMD3(repeating: max(0.01, 1 - st / 1.05))
        }
    }

    /// Aim marks are white, except on snow and ice where white vanishes: there they're ink.
    private var aimTint = UIColor.white
    private func applyAimTint(_ g: Game) {
        let pale = ["glacier", "moon"].contains(g.hole.theme.id)
        let c = pale ? UIColor(hex: "#2b2541") : UIColor.white
        guard c != aimTint else { return }
        aimTint = c
        // Ink marks are drawn more solid than white ones, or they look grey and faint.
        let opacity: [ObjectIdentifier: (Float, Float)] = [ObjectIdentifier(landRing): (0.75, 0.9), ObjectIdentifier(arcTube): (0.4, 0.75)]
        for e in [landRing, arcTube] + dots {
            guard var mats = e.model?.materials else { continue }
            let o = opacity[ObjectIdentifier(e)] ?? (0.7, 0.9)
            for i in mats.indices {
                if var m = mats[i] as? UnlitMaterial {
                    m.color = .init(tint: c)
                    m.blending = .transparent(opacity: .init(floatLiteral: pale ? o.1 : o.0))
                    mats[i] = m
                }
            }
            e.model?.materials = mats
        }
    }

    /// Works out a hole's world on a background thread.
    private func prepare(_ H: Hole) {
        guard !preparing.contains(where: { $0 === H }), !preps.contains(where: { $0.hole === H }) else { return }
        preparing.append(H)
        Task.detached(priority: .userInitiated) { [weak self] in
            let prep = WorldBuilder.prepare(H)
            await self?.prepared(prep)
        }
    }

    private func prepared(_ prep: WorldBuilder.Prep) {
        preparing.removeAll { $0 === prep.hole }
        preps.append(prep)
        // Keep only a few: the hole being played, the next one, and one spare.
        if preps.count > 3 { preps.removeFirst(preps.count - 3) }
    }

    /// Gets a hole that's coming up ready: makes it (if the course hasn't yet) and works out its world,
    /// all off the main thread.
    private func prefetch(_ course: Course, _ index: Int) {
        guard !prefetched.contains(where: { $0.course === course && $0.index == index }) else { return }
        prefetched.append((course, index))
        if prefetched.count > 3 { prefetched.removeFirst() }
        Task.detached(priority: .utility) { [weak self] in
            let H = course.hole(index)
            await self?.prepare(H)
        }
    }

    private func rebuild(_ g: Game, _ prep: WorldBuilder.Prep) {
        applyAimTint(g)
        world?.removeFromParent()
        let built = WorldBuilder.build(g.hole, prep: prep)
        world = built.world
        pole = built.pole
        flag = built.flag
        root.addChild(built.world)
        props = built.props.map { e in
            let s = Double(e.scale.x)
            return (e, Double(e.position.x), Double(e.position.z), max(1.5, 3.2 * s), 1.0)
        }
        shells = built.shells
        greenGrid.build(g.hole, lines: prep.green)
        builtVersion = g.holeVersion
        pinUp = 0
        let o = overviewPose(g.hole)
        camPos = o.pos
        camLook = o.look
        lastBall = [g.ballDraw.x, g.ballDraw.z]
        clubDistKey = ""
    }

    /// Trees and other props between the camera and the ball (or close to the camera) fade out,
    /// so they never hide the ball or the shot.
    private func fadeProps(_ g: Game, ball b: Vec3, dt: Double) {
        let ax = camPos.x, az = camPos.z
        let ex = b.x, ez = b.z
        let vx = ex - ax, vz = ez - az, len2 = max(1e-6, vx * vx + vz * vz)
        for i in props.indices {
            let pr = props[i]
            let t = ((pr.x - ax) * vx + (pr.z - az) * vz) / len2
            let tc = min(max(t, 0), 1)
            let d = hypot(pr.x - (ax + vx * tc), pr.z - (az + vz * tc))
            let near = hypot(pr.x - ax, pr.z - az) < pr.r + 6
            let blocks = (t > -0.05 && t < 1.05 && d < pr.r + 2.5) || near
            let target = (blocks && !g.overview) ? 0.0 : 1.0
            let f = pr.fade + (target - pr.fade) * min(1, dt * 10)
            if abs(f - pr.fade) > 0.002 || (f < 1 && target == 1) {
                props[i].fade = abs(f - target) < 0.01 ? target : f
                pr.entity.components.set(OpacityComponent(opacity: Float(props[i].fade)))
                pr.entity.isEnabled = props[i].fade > 0.02
            }
        }
    }

    /// An outline shell is drawn from the inside, so with the camera inside one (or just at its
    /// edge) it would fill the view with ink. Hide any shell the camera is in or very near.
    private func hideShellsAroundCamera() {
        let c = SIMD3<Float>(Float(camPos.x), Float(camPos.y), Float(camPos.z))
        for e in shells {
            // Shells are unit shapes of half-size 1, so in their own space "inside" is within 1.
            let local = e.convert(position: c, from: nil)
            let inside = abs(local.x) < 1.35 && abs(local.y) < 1.35 && abs(local.z) < 1.35
            e.isEnabled = !inside
        }
    }

    // MARK: friends' balls (challenges)

    private func updateRivals(_ g: Game) {
        let list = g.rivals
        let key = list.map { $0.id + $0.color }.joined(separator: ",")
        if key != rivalKey {
            rivalKey = key
            for r in rivalBalls { r.ball.removeFromParent(); r.label.removeFromParent() }
            rivalBalls = list.map { r in
                let ball = ModelEntity(mesh: BallTexture.mesh(radius: 0.45),
                                       materials: [SimpleMaterial(color: UIColor(hex: r.color), roughness: 0.5, isMetallic: false)])
                ball.scale = SIMD3(repeating: Float(Self.ballLook))
                root.addChild(ball)
                let label = Entity()
                let text = ModelEntity(mesh: .generateText(r.shortName, extrusionDepth: 0.04,
                                                          font: .systemFont(ofSize: 0.55, weight: .heavy),
                                                          containerFrame: .zero, alignment: .center, lineBreakMode: .byTruncatingTail),
                                       materials: [WorldBuilder.bright(UIColor(hex: r.color))])
                // Centre the text over the ball.
                let bounds = text.visualBounds(relativeTo: nil)
                text.position = [-bounds.center.x, 0, 0]
                label.addChild(text)
                label.components.set(BillboardComponent())
                root.addChild(label)
                return (ball, label)
            }
        }
        for (i, r) in list.enumerated() where i < rivalBalls.count {
            let show = r.visible && !r.holed
            let e = rivalBalls[i]
            e.ball.isEnabled = show
            e.label.isEnabled = show
            guard show else { continue }
            let b = r.draw
            e.ball.position = f3(b.x, b.y - Ball.radius * (1 - Self.ballLook) + 0.06, b.z)
            // Small up close; grows a little with distance so it stays readable, but never covers the hole.
            let d = simd_distance(SIMD3<Double>(b.x, b.y, b.z), camPos)
            let k = Float(min(2.5, max(0.45, d / 45)))
            // Near the cup the name would hide the flag: show just the ball.
            let nearCup = hypot(b.x - g.hole.cup.x, b.z - g.hole.cup.z) < 6 && !r.flying
            e.label.isEnabled = !nearCup
            e.label.position = f3(b.x, b.y + 0.8 + 0.5 * Double(k), b.z)
            e.label.scale = SIMD3(repeating: k)
        }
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
        // Usually your ball; a friend's while their shot is shown in a challenge.
        let b = g.camBall
        var V: SIMD3<Double>, VL: SIMD3<Double>, k: Double
        if g.overview || g.introT > 1.3 {
            let o = overviewPose(H)
            V = o.pos; VL = o.look
            k = 1 - pow(0.15, dt)
        } else if g.camFlying {
            let v = g.camVelocity, hv = hypot(v.x, v.z)
            // Follow the ball's heading only while it goes forward; if it bounces back (off a tree), keep
            // looking down the hole, so the camera never spins round to face the tee.
            let ax = sin(g.camYaw), az = cos(g.camYaw)
            let forward = hv > 3 && (v.x * ax + v.z * az) / hv > 0.3
            let fx = forward ? v.x / hv : ax, fz = forward ? v.z / hv : az
            // Back and up a little, looking ahead, so the green stays in view while the ball flies.
            V = [b.x - fx * 19, b.y + 8.5, b.z - fz * 19]
            VL = [b.x + fx * 12, b.y - 1, b.z + fz * 12]
            k = 1 - pow(0.04, dt)
        } else {
            let fx = sin(g.aimYaw), fz = cos(g.aimYaw)
            if g.club == .putter {
                V = [b.x - fx * 11, b.y + 6.5, b.z - fz * 11]
                VL = [b.x + fx * 5, b.y - 2.2, b.z + fz * 5]
            } else {
                // A little further back and looking a little nearer than the web game, so the ball sits
                // higher on screen, clear of the club rack.
                let D = clubDistance(g), back = 16 + D * 0.05, h = 9 + D * 0.05
                // Look far enough ahead that the ball sits about 12 degrees below the screen centre,
                // clear of the club rack, whatever the camera height.
                let L = max(8, h / tan(atan(h / back) - 0.21) - back)
                V = [b.x - fx * back, b.y + h, b.z - fz * back]
                VL = [b.x + fx * L, b.y + 1.5, b.z + fz * L]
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

    private var puttKey = ""
    private var puttCache: [Vec3] = []

    /// Where a putt goes. While pulling: the real roll (same physics as the shot), sampled along the way.
    /// Before pulling: a short straight line showing the aim.
    private func puttPath(_ g: Game) -> [Vec3] {
        let b = g.ball.position, power = g.aimPower
        let key = "\(Int((power * 300).rounded())):\(Int((g.aimYaw * 600).rounded())):\(Int(b.x * 10)):\(Int(b.z * 10))"
        if key == puttKey { return puttCache }
        puttKey = key
        if power <= 0 {
            let fx = sin(g.aimYaw), fz = cos(g.aimYaw)
            puttCache = [Vec3(b.x + fx * 0.8, b.y, b.z + fz * 0.8), Vec3(b.x + fx * 6.5, b.y, b.z + fz * 6.5)]
            return puttCache
        }
        var ball = g.ball
        Shots.strike(g.hole, &ball, club: .putter, power: power, yaw: g.aimYaw)
        var pts = [ball.position]
        for i in 0..<(240 * 12) {
            if Physics.step(g.hole, &ball) != nil { break }
            if i % 12 == 0 { pts.append(ball.position) }
        }
        pts.append(ball.position)
        puttCache = pts
        return pts
    }

    private func landY(_ H: Hole, _ x: Double, _ z: Double) -> Double {
        let th = H.theme
        var y = th.kind == .terrain ? H.height(x, z) : (th.floorY ?? -50)
        if let t = H.top(x, z), t > y { y = t }
        if let sea = th.sea, y < sea { y = sea }
        return y
    }

    /// Ground height, or the water's surface where a pond covers it.
    private func surfaceY(_ g: Game, _ x: Double, _ z: Double) -> Double {
        var y = groundY(g, x, z)
        for p in g.hole.ponds where hypot(x - p.x, z - p.z) < p.r + 3.4 { y = max(y, p.base - 0.95) }
        if let sea = g.hole.theme.sea { y = max(y, sea) }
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

    /// A flat strip along a path, turned to face the camera. `from`/`to` pick a band across the
    /// width (0 = centre line, 1 = outer edge): the white body is 0...0.72, the ink edges 0.72...1
    /// on both sides.
    private static func ribbonMesh(_ pts: [Vec3], half: [Double], cam: SIMD3<Double>, from: Double, to: Double, edges: Bool = false, flat: Bool = false) -> MeshResource? {
        guard pts.count > 2 else { return nil }
        var pos: [SIMD3<Float>] = [], idx: [UInt32] = []
        var sides: [SIMD3<Double>] = []
        for i in 0..<pts.count {
            let a = pts[max(0, i - 1)], c = pts[min(pts.count - 1, i + 1)]
            let t = SIMD3<Double>(c.x - a.x, c.y - a.y, c.z - a.z)
            let p = SIMD3<Double>(pts[i].x, pts[i].y, pts[i].z)
            var sd = flat ? simd_cross(t, [0, 1, 0]) : simd_cross(t, cam - p)
            if simd_length(sd) < 1e-6 { sd = sides.last ?? [1, 0, 0] }
            sides.append(simd_normalize(sd))
        }
        let bands: [(Double, Double)] = edges ? [(from, to), (-to, -from)] : [(-to, to)]
        for (b0, b1) in bands {
            let base = UInt32(pos.count)
            for i in 0..<pts.count {
                let p = SIMD3<Double>(pts[i].x, pts[i].y, pts[i].z)
                let s0 = p + sides[i] * half[i] * b0, s1 = p + sides[i] * half[i] * b1
                pos.append(SIMD3<Float>(Float(s0.x), Float(s0.y), Float(s0.z)))
                pos.append(SIMD3<Float>(Float(s1.x), Float(s1.y), Float(s1.z)))
            }
            for i in 0..<UInt32(pts.count - 1) {
                let a = base + i * 2
                idx += [a, a + 1, a + 2, a + 1, a + 3, a + 2]
            }
        }
        var desc = MeshDescriptor(name: "arc")
        desc.positions = MeshBuffers.Positions(pos)
        desc.primitives = .triangles(idx)
        return try? MeshResource.generate(from: [desc])
    }

    private func f3(_ x: Double, _ y: Double, _ z: Double) -> SIMD3<Float> { SIMD3(Float(x), Float(y), Float(z)) }
}
