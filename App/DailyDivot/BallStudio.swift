import SwiftUI
import RealityKit
import UIKit

/// The 3D ball in the ball maker: spin it with a finger, or draw on it.
@MainActor @Observable
final class BallPainter {
    static let camZ: Float = 4.0, fov: Float = 34

    @ObservationIgnored let root = Entity()
    @ObservationIgnored let ball: ModelEntity
    @ObservationIgnored private let camera = PerspectiveCamera()
    @ObservationIgnored private var texture: TextureResource?
    @ObservationIgnored private var base: [UInt8]
    @ObservationIgnored private var paint: [UInt8]
    @ObservationIgnored private var history: [[UInt8]] = []
    @ObservationIgnored private var dirty = true
    /// Rows of the texture that changed since the last update (all of them after a colour or pattern change).
    @ObservationIgnored private var dirtyRows = 0..<BallTexture.h
    @ObservationIgnored private var pixels = [UInt8](repeating: 255, count: BallTexture.w * BallTexture.h * 4)
    @ObservationIgnored private var sinceRefresh = 1.0
    @ObservationIgnored private var lastDir: SIMD3<Float>?
    @ObservationIgnored private var spinVel = SIMD2<Float>(0, 0)
    @ObservationIgnored private var touching = false

    /// Something has been drawn (so Undo and Clear make sense).
    private(set) var canUndo = false
    private(set) var hasPaint = false

    init(design: BallDesign) {
        base = BallTexture.base(design)
        paint = BallPaint.decode(design.paint) ?? [UInt8](repeating: 0, count: BallTexture.w * BallTexture.h * 4)
        hasPaint = design.paint != nil
        ball = ModelEntity(mesh: BallTexture.mesh(radius: 1), materials: [BallTexture.material(design)])
        // Start tilted a touch toward you, like the swatches.
        ball.orientation = simd_quatf(angle: 0.35, axis: [1, 0, 0])
        root.addChild(ball)

        camera.camera.fieldOfViewInDegrees = Self.fov
        camera.position = [0, 0, Self.camZ]
        root.addChild(camera)

        // A plain backdrop, so the ball sits on the card colour rather than an empty scene.
        var back = UnlitMaterial(applyPostProcessToneMap: false)
        back.color = .init(tint: UIColor(hex: "#f3ede2"))
        let backdrop = ModelEntity(mesh: .generatePlane(width: 30, height: 30), materials: [back])
        backdrop.position = [0, 0, -6]
        root.addChild(backdrop)

        let key = DirectionalLight()
        key.light.intensity = 3600
        key.light.color = UIColor(hex: "#fff6e8")
        key.look(at: .zero, from: [-2, 3, 4], relativeTo: nil)
        root.addChild(key)
        let fill = DirectionalLight()
        fill.light.intensity = 1100
        fill.look(at: .zero, from: [3, -1, 3], relativeTo: nil)
        root.addChild(fill)
    }

    func setDesign(_ d: BallDesign) {
        base = BallTexture.base(d)
        dirtyRows = 0..<BallTexture.h
        dirty = true
    }

    /// Called every frame: coast the spin and update the texture (at most 30 times a second).
    func tick(_ dt: Double) {
        if !touching && simd_length(spinVel) > 0.0005 {
            rotate(by: spinVel * Float(dt * 60))
            spinVel *= Float(pow(0.2, dt))
        }
        sinceRefresh += dt
        if dirty && sinceRefresh > 1.0 / 30 {
            dirty = false
            sinceRefresh = 0
            BallTexture.compose(base: base, paint: hasPaint ? paint : nil, into: &pixels, rows: dirtyRows)
            dirtyRows = 0..<0
            guard let img = BallTexture.cgImage(pixels, alpha: false) else { return }
            if let texture {
                try? texture.replace(withImage: img, options: .init(semantic: .color))
            } else if let t = try? TextureResource(image: img, options: .init(semantic: .color)) {
                texture = t
                ball.model?.materials = [BallTexture.material(texture: t)]
            }
        }
    }

    // MARK: spinning

    @ObservationIgnored private var lastDrag: CGPoint?

    func spinDrag(_ p: CGPoint) {
        touching = true
        if let l = lastDrag {
            let d = SIMD2<Float>(Float(p.x - l.x), Float(p.y - l.y)) * 0.012
            rotate(by: d)
            spinVel = spinVel * 0.5 + d * 0.5
        } else {
            spinVel = .zero
        }
        lastDrag = p
    }

    func spinEnd() {
        touching = false
        lastDrag = nil
    }

    private func rotate(by d: SIMD2<Float>) {
        let qy = simd_quatf(angle: d.x, axis: [0, 1, 0]), qx = simd_quatf(angle: d.y, axis: [1, 0, 0])
        ball.orientation = simd_normalize(qx * qy * ball.orientation)
    }

    // MARK: drawing

    /// The point on the ball under a touch, as a direction in the ball's own frame.
    private func hit(_ p: CGPoint, in size: CGSize) -> SIMD3<Float>? {
        guard size.width > 0, size.height > 0 else { return nil }
        let t = tan(Self.fov / 2 * .pi / 180)
        let x = Float(2 * p.x / size.width - 1) * t * Float(size.width / size.height)
        let y = Float(1 - 2 * p.y / size.height) * t
        let o = SIMD3<Float>(0, 0, Self.camZ), d = simd_normalize(SIMD3<Float>(x, y, -1))
        let b = simd_dot(o, d), c = simd_dot(o, o) - 1, disc = b * b - c
        guard disc >= 0 else { return nil }
        let world = o + d * (-b - disc.squareRoot())
        return simd_normalize(ball.orientation.inverse.act(world))
    }

    func drawDrag(_ p: CGPoint, in size: CGSize, color: String, size brush: Float) {
        if !touching {
            touching = true
            spinVel = .zero
            history.append(paint)
            if history.count > 25 { history.removeFirst() }
            canUndo = true
        }
        guard let d = hit(p, in: size) else { lastDir = nil; return }
        let c = BallTexture.rgb(color) * 255
        if let l = lastDir {
            // Fill the gap from the last point so quick strokes stay joined.
            let ang = acos(max(-1, min(1, simd_dot(l, d))))
            let steps = max(1, Int(ang / (brush * 0.35)))
            for s in 1...steps {
                let k = Float(s) / Float(steps)
                stamp(simd_normalize(l * (1 - k) + d * k), brush, c)
            }
        } else {
            stamp(d, brush, c)
        }
        lastDir = d
        hasPaint = true
        dirty = true
    }

    func drawEnd() {
        touching = false
        lastDir = nil
    }

    /// Paint a round dot of angular radius `a` centred on direction `c`, with a soft one-texel edge.
    private func stamp(_ c: SIMD3<Float>, _ a: Float, _ col: SIMD3<Float>) {
        let w = BallTexture.w, h = BallTexture.h
        let (ci, cj) = BallTexture.texel(c)
        let edge = Float.pi / Float(h)
        let jr = Int((a + edge) / .pi * Float(h)) + 1
        let j0 = max(0, Int(cj) - jr), j1 = min(h - 1, Int(cj) + jr)
        markRows(j0..<(j1 + 1))
        for j in j0...j1 {
            let s = sin((Float(j) + 0.5) / Float(h) * .pi)
            let ir = s < 0.02 ? w / 2 : min(w / 2, Int((a + edge) / s / (2 * .pi) * Float(w)) + 1)
            for di in -ir...ir {
                let i = ((Int(ci) + di) % w + w) % w
                let d = BallTexture.direction(Float(i) + 0.5, Float(j) + 0.5)
                let ang = acos(max(-1, min(1, simd_dot(d, c))))
                let cover = max(0, min(1, (a - ang) / edge + 0.5))
                if cover <= 0 { continue }
                let o = (j * w + i) * 4
                let ea = Float(paint[o + 3]) / 255
                let oa = cover + ea * (1 - cover)
                for k in 0..<3 {
                    let v = (col[k] * cover + Float(paint[o + k]) * ea * (1 - cover)) / oa
                    paint[o + k] = UInt8(max(0, min(255, v)))
                }
                paint[o + 3] = UInt8(min(255, oa * 255))
            }
        }
    }

    private func markRows(_ r: Range<Int>) {
        dirtyRows = dirtyRows.isEmpty ? r : min(dirtyRows.lowerBound, r.lowerBound)..<max(dirtyRows.upperBound, r.upperBound)
    }

    func undo() {
        guard let last = history.popLast() else { return }
        paint = last
        dirtyRows = 0..<BallTexture.h
        canUndo = !history.isEmpty
        hasPaint = last.contains { $0 != 0 }
        dirty = true
    }

    func clear() {
        guard hasPaint else { return }
        history.append(paint)
        canUndo = true
        paint = [UInt8](repeating: 0, count: paint.count)
        dirtyRows = 0..<BallTexture.h
        hasPaint = false
        dirty = true
    }

    /// The drawing, ready to keep in the design.
    func encoded() -> Data? { hasPaint ? BallPaint.encode(paint) : nil }

    /// The middle of the drawing, as a direction on the ball, so the drawn side can be shown facing you.
    func drawingFront() -> [Float]? {
        guard hasPaint else { return nil }
        var sum = SIMD3<Float>(0, 0, 0)
        let w = BallTexture.w, h = BallTexture.h
        for j in Swift.stride(from: 0, to: h, by: 2) {
            let s = sin((Float(j) + 0.5) / Float(h) * .pi)
            for i in Swift.stride(from: 0, to: w, by: 2) {
                let a = Float(paint[(j * w + i) * 4 + 3])
                if a > 0 { sum += BallTexture.direction(Float(i) + 0.5, Float(j) + 0.5) * a * s }
            }
        }
        // A drawing all the way round has no single front: show the side that was facing you instead.
        if simd_length(sum) < 1 { return facingNow() }
        let f = simd_normalize(sum)
        return [f.x, f.y, f.z]
    }

    private func facingNow() -> [Float] {
        let f = simd_normalize(ball.orientation.inverse.act(SIMD3<Float>(0, 0, 1)))
        return [f.x, f.y, f.z]
    }
}

/// The 3D ball on a plain card. Drag spins it, or draws when drawing is on.
struct BallStudioView: View {
    let painter: BallPainter
    let drawing: Bool
    let brushColor: String
    let brushSize: Float
    @State private var updates: EventSubscription?

    var body: some View {
        GeometryReader { geo in
            RealityView { content in
                content.camera = .virtual
                content.add(painter.root)
                updates = content.subscribe(to: SceneEvents.Update.self) { event in
                    MainActor.assumeIsolated { painter.tick(event.deltaTime) }
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .local)
                    .onChanged { v in
                        if drawing { painter.drawDrag(v.location, in: geo.size, color: brushColor, size: brushSize) } else { painter.spinDrag(v.location) }
                    }
                    .onEnded { _ in
                        if drawing { painter.drawEnd() } else { painter.spinEnd() }
                    }
            )
        }
    }
}
