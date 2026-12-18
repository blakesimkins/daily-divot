import RealityKit
import UIKit
import DivotCore

/// Putting read: a faint grid draped over the ground around the cup, so rises and dips show,
/// with steeper bits drawn brighter, and small dots that drift downhill the way a ball would.
/// Shown only while aiming a putt. Drawing only: physics never changes.
@MainActor
final class GreenGrid {
    let root = Entity()
    private let flat = ModelEntity()
    private let steep = ModelEntity()
    private var flow: [(e: ModelEntity, x: Double, z: Double, age: Double, life: Double)] = []
    private var hole: Hole?
    private var spots: [(x: Double, z: Double)] = []   // sloped places dots can start from
    private var shown = 0.0

    /// Half-width of the gridded square around the cup, and line spacing (yards).
    nonisolated private static let reach = 26.0
    nonisolated private static let step = 1.6
    /// Slope (rise per yard) above which a line counts as steep.
    nonisolated private static let steepAt = 0.07

    init() {
        root.addChild(flat)
        root.addChild(steep)
        let dotMesh = MeshResource.generateSphere(radius: 0.16)
        for _ in 0..<44 {
            let d = ModelEntity(mesh: dotMesh, materials: [UnlitMaterial()])
            d.scale = [1, 0.4, 1]
            d.isEnabled = false
            root.addChild(d)
            flow.append((d, 0, 0, 0, 1))
        }
        root.isEnabled = false
    }

    private static func mat(_ c: UIColor, _ opacity: Double) -> UnlitMaterial {
        var m = UnlitMaterial(applyPostProcessToneMap: false)
        m.color = .init(tint: c)
        m.blending = .transparent(opacity: .init(floatLiteral: Float(opacity)))
        m.faceCulling = .none
        return m
    }

    nonisolated private static func slope(_ H: Hole, _ x: Double, _ z: Double) -> (gx: Double, gz: Double, s: Double) {
        let e = 0.5
        let gx = (H.height(x + e, z) - H.height(x - e, z)) / (2 * e)
        let gz = (H.height(x, z + e) - H.height(x, z - e)) / (2 * e)
        return (gx, gz, hypot(gx, gz))
    }

    /// Water, sand and the like don't get grid lines: only ground a putt could roll on.
    nonisolated private static func rollable(_ H: Hole, _ x: Double, _ z: Double) -> Bool {
        if let sea = H.theme.sea, H.height(x, z) < sea + 0.2 { return false }
        for p in H.ponds where hypot(x - p.x, z - p.z) < p.r + 2 { return false }
        for b in H.bunkers where hypot(x - b.x, z - b.z) < b.r { return false }
        return H.height(x, z) > -40
    }

    /// The grid's lines and the places flow dots can start, worked out off the main thread
    /// (see `WorldBuilder.prepare`).
    struct Lines {
        var flat: (p: [SIMD3<Float>], i: [UInt32]) = ([], [])
        var steep: (p: [SIMD3<Float>], i: [UInt32]) = ([], [])
        var spots: [(x: Double, z: Double)] = []
    }

    nonisolated static func lines(_ H: Hole) -> Lines {
        var out = Lines()
        guard H.theme.kind == .terrain else { return out }
        var fp: [SIMD3<Float>] = [], fi: [UInt32] = []
        var sp: [SIMD3<Float>] = [], si: [UInt32] = []
        let R = Self.reach, st = Self.step, half = 0.055
        let cx = H.cup.x, cz = H.cup.z
        let n = Int(R / st)
        // Lines both ways, cut into short pieces so each can follow the ground and be judged on its own slope.
        for axis in 0..<2 {
            for li in -n...n {
                let along = Double(li) * st
                var t = -R
                while t < R {
                    let t1 = t + 0.8
                    let (x0, z0, x1, z1) = axis == 0
                        ? (cx + along, cz + t, cx + along, cz + t1)
                        : (cx + t, cz + along, cx + t1, cz + along)
                    t = t1
                    let mx = (x0 + x1) / 2, mz = (z0 + z1) / 2
                    let r = hypot(mx - cx, mz - cz)
                    if r > R || r < 1.6 || !Self.rollable(H, mx, mz) { continue }
                    let s = Self.slope(H, mx, mz).s
                    let y0 = H.height(x0, z0) + 0.07, y1 = H.height(x1, z1) + 0.07
                    // Flat ribbon: offset sideways in the ground plane.
                    let ox = axis == 0 ? half : 0, oz = axis == 0 ? 0 : half
                    let quad: [SIMD3<Float>] = [
                        [Float(x0 - ox), Float(y0), Float(z0 - oz)], [Float(x0 + ox), Float(y0), Float(z0 + oz)],
                        [Float(x1 - ox), Float(y1), Float(z1 - oz)], [Float(x1 + ox), Float(y1), Float(z1 + oz)],
                    ]
                    if s > Self.steepAt {
                        let b = UInt32(sp.count); sp += quad; si += [b, b + 1, b + 2, b + 1, b + 3, b + 2]
                    } else {
                        let b = UInt32(fp.count); fp += quad; fi += [b, b + 1, b + 2, b + 1, b + 3, b + 2]
                    }
                }
            }
        }
        out.flat = (fp, fi)
        out.steep = (sp, si)
        // Places where flow dots can start: anywhere in reach that tilts enough to roll.
        var x = cx - R
        while x <= cx + R {
            var z = cz - R
            while z <= cz + R {
                if hypot(x - cx, z - cz) < R - 2, Self.rollable(H, x, z), Self.slope(H, x, z).s > Self.steepAt * 0.6 { out.spots.append((x, z)) }
                z += 1.2
            }
            x += 1.2
        }
        return out
    }

    func build(_ H: Hole, lines: Lines? = nil) {
        hole = H
        flow.indices.forEach { flow[$0].e.isEnabled = false }
        let L = lines ?? Self.lines(H)
        spots = L.spots
        guard H.theme.kind == .terrain else {
            flat.model = nil
            steep.model = nil
            return
        }
        let pale = ["glacier", "moon"].contains(H.theme.id)
        let ink = UIColor(hex: "#2b2541")
        let lineColor = pale ? ink : .white
        let hot = pale ? UIColor(hex: "#3a86ff") : UIColor(hex: "#ffc21a")
        flat.model = Self.model(L.flat.p, L.flat.i, Self.mat(lineColor, pale ? 0.35 : 0.22))
        steep.model = Self.model(L.steep.p, L.steep.i, Self.mat(hot, pale ? 0.85 : 0.9))
        let dotMat = Self.mat(lineColor, pale ? 0.85 : 0.8)
        for i in flow.indices {
            flow[i].e.model?.materials = [dotMat]
            flow[i].age = Double(i) / Double(flow.count) * 1.8   // staggered start
            flow[i].life = 0
        }
    }

    private static func model(_ p: [SIMD3<Float>], _ i: [UInt32], _ m: UnlitMaterial) -> ModelComponent? {
        guard !p.isEmpty else { return nil }
        var d = MeshDescriptor(name: "grid")
        d.positions = MeshBuffers.Positions(p)
        d.primitives = .triangles(i)
        guard let mesh = try? MeshResource.generate(from: [d]) else { return nil }
        return ModelComponent(mesh: mesh, materials: [m])
    }

    /// `show` is true while a putt is being aimed.
    func update(show: Bool, dt: Double) {
        shown = show ? min(1, shown + dt * 3) : max(0, shown - dt * 4)
        root.isEnabled = shown > 0.01
        guard root.isEnabled, let H = hole else { return }
        let k = Float(shown)
        flat.components[OpacityComponent.self] = OpacityComponent(opacity: k)
        steep.components[OpacityComponent.self] = OpacityComponent(opacity: k)
        guard !spots.isEmpty else { flow.forEach { $0.e.isEnabled = false }; return }
        for i in flow.indices {
            var f = flow[i]
            f.age += dt
            if f.age >= f.life {
                let s = spots[Int.random(in: 0..<spots.count)]
                f = (f.e, s.x + Double.random(in: -0.6...0.6), s.z + Double.random(in: -0.6...0.6), 0, Double.random(in: 1.4...2.2))
            }
            // Drift downhill, faster where it's steeper (capped so it stays readable).
            let g = Self.slope(H, f.x, f.z)
            if g.s > 0.005 {
                let v = min(4.5, 1.2 + g.s * 22)
                f.x -= g.gx / g.s * v * dt
                f.z -= g.gz / g.s * v * dt
            }
            let fade = min(1, f.age / 0.3, (f.life - f.age) / 0.4)
            f.e.isEnabled = g.s > Self.steepAt * 0.4
            f.e.position = [Float(f.x), Float(H.height(f.x, f.z) + 0.1), Float(f.z)]
            let sc = Float(max(0, fade)) * k
            f.e.scale = [sc, 0.4 * sc, sc]
            flow[i] = f
        }
    }
}
