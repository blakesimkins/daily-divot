import RealityKit
import UIKit
import DivotCore

/// Surface colours from the web game.
enum SurfaceColor {
    static let hex: [Surface: String] = [
        .fair: "#7ad86a", .rough: "#2f8a3a", .sand: "#f3d68c", .green: "#a4ec86",
        .wood: "#c4874e", .bounce: "#ff6b8b", .ice: "#e2f8ff", .snow: "#ffffff",
        .roof: "#8a8ea3", .turf: "#7be06a", .carpet: "#e0734f", .counter: "#f4f1ea",
        .rock: "#6a5866", .ash: "#9a8183", .moon: "#d8d5e4", .dust: "#aaa5bd",
        .metal: "#b4bccc", .rug: "#6fd0a8", .floor: "#b77a4b", .oob: "#2f7a3a",
    ]
    static func of(_ s: Surface) -> String { hex[s] ?? "#7ad86a" }
}

/// Collects flat-shaded triangles, each tagged with a colour, into one model.
struct MeshBatch {
    private(set) var positions: [SIMD3<Float>] = []
    private(set) var normals: [SIMD3<Float>] = []
    private(set) var faceMaterials: [UInt32] = []
    private(set) var colors: [UIColor] = []
    private var colorIndex: [String: UInt32] = [:]

    mutating func material(_ key: String, _ color: @autoclosure () -> UIColor) -> UInt32 {
        if let i = colorIndex[key] { return i }
        let i = UInt32(colors.count)
        colors.append(color())
        colorIndex[key] = i
        return i
    }

    /// Adds a triangle facing upward-ish (winding is fixed so the normal points along `up`).
    mutating func triangle(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>, material m: UInt32, up: SIMD3<Float>? = nil) {
        var b = b, c = c
        var n = simd_cross(b - a, c - a)
        if let up, simd_dot(n, up) < 0 { swap(&b, &c); n = -n }
        let l = simd_length(n)
        n = l > 0 ? n / l : SIMD3<Float>(0, 1, 0)
        positions += [a, b, c]
        normals += [n, n, n]
        faceMaterials.append(m)
    }

    @MainActor func model(name: String) -> ModelEntity? {
        guard !positions.isEmpty else { return nil }
        var d = MeshDescriptor(name: name)
        d.positions = MeshBuffers.Positions(positions)
        d.normals = MeshBuffers.Normals(normals)
        d.primitives = .triangles((0..<UInt32(positions.count)).map { $0 })
        d.materials = .perFace(faceMaterials)
        guard let mesh = try? MeshResource.generate(from: [d]) else { return nil }
        return ModelEntity(mesh: mesh, materials: colors.map { WorldBuilder.matte($0) })
    }
}

@MainActor
enum WorldBuilder {
    static func matte(_ c: UIColor) -> RealityKit.Material {
        SimpleMaterial(color: c, roughness: 1, isMetallic: false)
    }

    static func matte(_ hex: String) -> RealityKit.Material { matte(UIColor(hex: hex)) }

    static func glow(_ hex: String) -> RealityKit.Material { bright(UIColor(hex: hex)) }

    /// Unlit colour shown exactly as given (no tone mapping, which would turn white grey).
    static func bright(_ c: UIColor) -> UnlitMaterial {
        var m = UnlitMaterial(applyPostProcessToneMap: false)
        m.color = .init(tint: c)
        return m
    }

    static func box(_ w: Double, _ h: Double, _ d: Double, _ hex: String) -> ModelEntity {
        ModelEntity(mesh: .generateBox(width: Float(w), height: Float(h), depth: Float(d)), materials: [matte(hex)])
    }

    static func sphere(_ r: Double, _ hex: String) -> ModelEntity {
        ModelEntity(mesh: .generateSphere(radius: Float(r)), materials: [matte(hex)])
    }

    static func cylinder(_ r: Double, _ h: Double, _ hex: String) -> ModelEntity {
        ModelEntity(mesh: .generateCylinder(height: Float(h), radius: Float(r)), materials: [matte(hex)])
    }

    static func cone(_ r: Double, _ h: Double, _ hex: String) -> ModelEntity {
        ModelEntity(mesh: .generateCone(height: Float(h), radius: Float(r)), materials: [matte(hex)])
    }

    static func at(_ e: Entity, _ x: Double, _ y: Double, _ z: Double) -> Entity {
        e.position = SIMD3(Float(x), Float(y), Float(z))
        return e
    }

    /// A flat ring in the XZ plane, visible from above and below.
    static func ringMesh(inner: Float, outer: Float, segments: Int = 32) -> MeshResource {
        var pos: [SIMD3<Float>] = [], idx: [UInt32] = [], nrm: [SIMD3<Float>] = []
        for i in 0...segments {
            let a = Float(i) / Float(segments) * 2 * .pi
            pos.append([sin(a) * inner, 0, cos(a) * inner])
            pos.append([sin(a) * outer, 0, cos(a) * outer])
            nrm += [[0, 1, 0], [0, 1, 0]]
        }
        for i in 0..<segments {
            let a = UInt32(i * 2), b = a + 1, c = a + 2, d = a + 3
            idx += [a, c, b, b, c, d]   // top
            idx += [a, b, c, b, d, c]   // bottom
        }
        var desc = MeshDescriptor(name: "ring")
        desc.positions = MeshBuffers.Positions(pos)
        desc.normals = MeshBuffers.Normals(nrm)
        desc.primitives = .triangles(idx)
        return (try? MeshResource.generate(from: [desc])) ?? .generateSphere(radius: outer)
    }

    // MARK: world

    /// Builds everything that belongs to one hole: ground, water, props, cup and flag.
    static func build(_ H: Hole) -> (world: Entity, pole: Entity, flag: Entity) {
        let th = H.theme
        let world = Entity()
        world.name = "world"
        let D = dir(H.tee, H.cup), Rt = (x: -D.z, z: D.x)

        world.addChild(sky(th))

        if th.kind == .terrain {
            if let ground = terrain(H, D: D, Rt: Rt) { world.addChild(ground) }
            let baseY: Double = th.sea != nil ? th.sea! - 4 : (th.id == "house" ? -0.8 : -6)
            let baseColor = th.sea != nil ? "#e8c98a" : (th.id == "house" ? "#b77a4b" : SurfaceColor.of(th.oob))
            let base = ModelEntity(mesh: .generatePlane(width: 4000, depth: 4000), materials: [matte(baseColor)])
            world.addChild(at(base, 0, baseY, 0))
        } else {
            let floor = ModelEntity(mesh: .generatePlane(width: 4000, depth: 4000), materials: [matte(th.floorColor ?? "#3b3550")])
            world.addChild(at(floor, 0, th.floorY ?? -50, 0))
        }

        // Water and lava.
        if let sea = th.sea {
            let m = ModelEntity(mesh: .generatePlane(width: 4000, depth: 4000), materials: [matte("#2fa8e0")])
            world.addChild(at(m, 0, sea, 0))
        }
        for p in H.ponds {
            let m = cylinder(p.r + 3.2, 0.1, "#36a9e6")
            world.addChild(at(m, p.x, p.base - 1, p.z))
        }
        for b in H.bands where b.kind != .void {
            let lava = b.kind == .lava
            let m = ModelEntity(mesh: .generateBox(width: Float((H.fairwayHalfWidth + 60) * 2), height: 0.1, depth: Float(b.halfWidth * 2 + 6)),
                                materials: [lava ? glow("#ff6a2b") : matte("#36a9e6")])
            m.orientation = simd_quatf(angle: Float(atan2(b.tx, b.tz)), axis: [0, 1, 0])
            world.addChild(at(m, b.x, b.base - 1.2, b.z))
        }

        // Obstacles.
        for o in H.boxes {
            let g = Entity()
            g.position = SIMD3(Float(o.x), Float(o.y), Float(o.z))
            g.orientation = simd_quatf(angle: Float(o.yaw), axis: [0, 1, 0])
            let main = o.kind == "rock"
                ? ModelEntity(mesh: .generateSphere(radius: Float(o.hx * 1.1)), materials: [matte(o.color)])
                : box(o.hx * 2, o.hy * 2, o.hz * 2, o.color)
            g.addChild(main)
            if o.green {
                let lx = H.cup.x - o.x, lz = H.cup.z - o.z, c = cos(o.yaw), s = sin(o.yaw)
                let gp = cylinder(H.greenRadius, 0.08, SurfaceColor.of(th.green))
                g.addChild(at(gp, lx * c - lz * s, o.hy + 0.04, lx * s + lz * c))
            }
            world.addChild(g)
        }
        for o in H.cylinders where !o.kind.isEmpty {
            let h = o.y1 - o.y0
            world.addChild(at(cylinder(o.r, h, o.color.isEmpty ? "#c4874e" : o.color), o.x, o.y0 + h / 2, o.z))
        }
        for d in H.decor {
            let g = decor(d.kind)
            g.position = SIMD3(Float(d.x), Float(d.y), Float(d.z))
            g.scale = SIMD3(repeating: Float(d.scale))
            world.addChild(g)
        }

        backdrop(H, world: world, D: D)

        // Cup, pin and flag.
        let cup = ModelEntity(mesh: .generateCylinder(height: 0.06, radius: 1.35), materials: [matte("#f4f1e6")])
        world.addChild(at(cup, H.cup.x, H.cup.y + 0.03, H.cup.z))
        let hole = ModelEntity(mesh: .generateCylinder(height: 0.08, radius: 1.1), materials: [bright(UIColor(hex: "#120c14"))])
        world.addChild(at(hole, H.cup.x, H.cup.y + 0.04, H.cup.z))
        let pole = at(cylinder(0.12, 9, "#ffffff"), H.cup.x, H.cup.y + 4.5, H.cup.z)
        world.addChild(pole)
        let flag = Entity()
        let cloth = box(3.6, 2.4, 0.08, th.flagColor)
        cloth.position = [1.8, -1.2, 0]
        flag.addChild(cloth)
        flag.position = SIMD3(Float(H.cup.x), Float(H.cup.y + 9), Float(H.cup.z))
        flag.orientation = simd_quatf(angle: Float(atan2(H.wind.x, H.wind.z) - .pi / 2), axis: [0, 1, 0])
        world.addChild(flag)

        // Tee markers.
        for s in [-1.0, 1.0] {
            world.addChild(at(sphere(0.3, "#ff5a5f"), H.tee.x + Rt.x * 4 * s, H.tee.y + 0.2, H.tee.z + Rt.z * 4 * s))
        }
        return (world, pole, flag)
    }

    static func dir(_ a: Vec3, _ b: Vec3) -> (x: Double, z: Double) {
        let dx = b.x - a.x, dz = b.z - a.z, l = hypot(dx, dz)
        return l > 0 ? (dx / l, dz / l) : (0, 1)
    }

    /// The ground, as a grid aligned with the hole, coloured by surface (same grid as the web game).
    static func terrain(_ H: Hole, D: (x: Double, z: Double), Rt: (x: Double, z: Double)) -> ModelEntity? {
        let th = H.theme
        var U = 40.0
        for p in H.path { U = max(U, abs(p.x * Rt.x + p.z * Rt.z) + H.fairwayHalfWidth + 60) }
        let v0 = -60.0, v1 = hypot(H.cup.x, H.cup.z) + 60
        let nu = min(220, Int(U.rounded(.up))), nv = min(320, Int(((v1 - v0) / 2).rounded(.up)))

        var grid = [SIMD3<Float>](repeating: .zero, count: (nu + 1) * (nv + 1))
        for j in 0...nv {
            for i in 0...nu {
                let u = -U + 2 * U * Double(i) / Double(nu), v = v0 + (v1 - v0) * Double(j) / Double(nv)
                let x = D.x * v + Rt.x * u, z = D.z * v + Rt.z * u
                grid[j * (nu + 1) + i] = SIMD3(Float(x), Float(H.height(x, z)), Float(z))
            }
        }

        var batch = MeshBatch()
        let up = SIMD3<Float>(0, 1, 0)
        for j in 0..<nv {
            for i in 0..<nu {
                let a = grid[j * (nu + 1) + i], b = grid[j * (nu + 1) + i + 1]
                let c = grid[(j + 1) * (nu + 1) + i], d = grid[(j + 1) * (nu + 1) + i + 1]
                let cx = Double(a.x + b.x + c.x + d.x) / 4, cz = Double(a.z + b.z + c.z + d.z) / 4
                let h = Double(a.y + b.y + c.y + d.y) / 4
                let v = v0 + (v1 - v0) * (Double(j) + 0.5) / Double(nv)
                let s = H.surface(cx, cz)
                var key = SurfaceColor.of(s)
                if h < -20 { key = "#1b1530" }
                else if let sea = th.sea, h < sea - 0.2 { key = "#e8c98a" }
                for bd in H.bands where bd.kind != .void && abs((cx - bd.x) * bd.tx + (cz - bd.z) * bd.tz) < bd.halfWidth && h < bd.base - 1 {
                    key = bd.kind == .lava ? "#3a1a1a" : "#2d6f9a"
                }
                for p in H.ponds where hypot(cx - p.x, cz - p.z) < p.r && h < p.base - 1 { key = "#2d6f9a" }
                // Mown stripes on the fairway, and a little colour noise like the web game.
                let stripe = s == th.fair && Int((v / 7).rounded(.down)) % 2 != 0
                let noise = ((i * 7 + j * 13) % 5)
                let shade = CGFloat(noise) * 0.014 + (stripe ? 0.07 : 0)
                let m = batch.material("\(key)/\(noise)/\(stripe)", UIColor(hex: key).darker(shade))
                batch.triangle(a, b, c, material: m, up: up)
                batch.triangle(b, d, c, material: m, up: up)
            }
        }
        return batch.model(name: "terrain")
    }

    static func decor(_ kind: String) -> Entity {
        let g = Entity()
        switch kind {
        case "tree":
            g.addChild(at(cylinder(0.7, 5, "#8a5630"), 0, 2.5, 0))
            for (a, b, c, r) in [(0.0, 6.5, 0.0, 3.0), (-1.6, 5.4, 0.6, 2.0), (1.5, 5.6, -0.5, 2.2)] {
                g.addChild(at(sphere(r, "#3fa34d"), a, b, c))
            }
        case "pine":
            g.addChild(at(cylinder(0.5, 2, "#6b4a2e"), 0, 1, 0))
            for i in 0..<3 {
                g.addChild(at(cone(3 - Double(i) * 0.7, 3, i == 2 ? "#ffffff" : "#2f7d5b"), 0, 3 + Double(i) * 2, 0))
            }
        case "palm":
            g.addChild(at(cylinder(0.4, 7.5, "#a8743f"), 0.4, 3.75, 0))
            for i in 0..<6 {
                let a = Double(i) / 6 * 2 * .pi
                let leaf = box(4, 0.15, 1, "#3fa34d")
                leaf.orientation = simd_quatf(angle: Float(-a), axis: [0, 1, 0]) * simd_quatf(angle: -0.35, axis: [0, 0, 1])
                g.addChild(at(leaf, 1 + cos(a) * 1.8, 7.3, sin(a) * 1.8))
            }
        case "spire":
            g.addChild(at(cone(2, 7, "#3a2530"), 0, 3, 0))
            let ember = ModelEntity(mesh: .generateCone(height: 1.4, radius: 0.8), materials: [glow("#ff7a2f")])
            g.addChild(at(ember, 0, 6.4, 0))
        case "antenna":
            g.addChild(at(cylinder(0.15, 6, "#cfd3e0"), 0, 3, 0))
            g.addChild(at(sphere(1.4, "#e8eaf2"), 0, 6, 0))
        case "plant":
            g.addChild(at(cylinder(1.8, 3.2, "#d9644a"), 0, 1.6, 0))
            g.addChild(at(sphere(2.2, "#4cc35a"), 0, 5, 0))
        default:
            g.addChild(at(box(1, 1, 1, "#888888"), 0, 0.5, 0))
        }
        return g
    }

    /// Distant hills and clouds around the hole.
    static func backdrop(_ H: Hole, world: Entity, D: (x: Double, z: Double)) {
        let th = H.theme
        var r = SeededRandom(seed: UInt32(42 + Int(H.length)))
        let mx = H.cup.x / 2, mz = H.cup.z / 2, Rd = H.length * 0.5 + 300
        func ring(_ n: Int, _ fn: (Double, Double, inout SeededRandom) -> Void) {
            for i in 0..<n {
                let a = Double(i) / Double(n) * .pi * 2 + r.next() * 0.2
                let k1 = 1 + r.next() * 0.3, k2 = 1 + r.next() * 0.3
                fn(mx + sin(a) * Rd * k1, mz + cos(a) * Rd * k2, &r)
            }
        }
        switch th.id {
        case "links", "cove":
            ring(18) { x, z, r in
                let s = 60 + r.next() * 80
                world.addChild(at(sphere(s, th.farColor), x, -s * 0.55 - (th.sea != nil ? 8 : 0), z))
            }
        case "glacier", "lava":
            ring(14) { x, z, r in
                let h = 120 + r.next() * 160
                world.addChild(at(cone(h * 0.7, h, th.farColor), x, h / 2 - 10, z))
            }
        case "moon":
            ring(14) { x, z, r in
                let s = 70 + r.next() * 70
                world.addChild(at(sphere(s, th.farColor), x, -s * 0.6, z))
            }
        case "city":
            ring(36) { x, z, r in
                let h = 100 + r.next() * 200, w = 30 + r.next() * 30
                world.addChild(at(box(w, h, w, ["#c9647a", "#8f6aa8", "#6b5b95", "#a65a8a"][Int(r.next() * 4)]), x, (th.floorY ?? -70) + h / 2, z))
            }
        default:
            break
        }
        if ["links", "glacier", "cove", "city"].contains(th.id) {
            for _ in 0..<12 {
                let cloud = Entity()
                for k in 0..<4 {
                    let puff = ModelEntity(mesh: .generateSphere(radius: Float(8 + r.next() * 8)), materials: [bright(.white)])
                    cloud.addChild(at(puff, Double(k) * 12 - 18, r.next() * 5, r.next() * 6))
                }
                let a = r.next() * .pi * 2, d = 200 + r.next() * 400
                cloud.position = SIMD3(Float(mx + sin(a) * d), Float(90 + r.next() * 60), Float(mz + cos(a) * d))
                world.addChild(cloud)
            }
        }
    }

    /// A big inside-out sphere with the world's sky gradient.
    static func sky(_ th: Theme) -> Entity {
        var mat = bright(UIColor(hex: th.skyBottom))
        if let tex = gradientTexture(top: th.skyTop, bottom: th.skyBottom) {
            mat.color = .init(tint: .white, texture: .init(tex))
        }
        mat.faceCulling = .front
        let e = ModelEntity(mesh: .generateSphere(radius: 2600), materials: [mat])
        e.name = "sky"
        return e
    }

    static func gradientTexture(top: String, bottom: String) -> TextureResource? {
        let w = 4, h = 256
        let space = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        // Sphere UVs run from the top (v = 1) to the bottom (v = 0). The lower half stays at the horizon colour.
        let colors = [UIColor(hex: top).cgColor, UIColor(hex: bottom).cgColor, UIColor(hex: bottom).cgColor] as CFArray
        guard let grad = CGGradient(colorsSpace: space, colors: colors, locations: [0, 0.5, 1]) else { return nil }
        ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: h), end: CGPoint(x: 0, y: 0), options: [])
        guard let img = ctx.makeImage() else { return nil }
        return try? TextureResource(image: img, options: .init(semantic: .color))
    }
}
