import RealityKit
import UIKit
import DivotCore

/// Surface colours from the web game.
enum SurfaceColor {
    static let hex: [Surface: String] = [
        .fair: "#78db6a", .rough: "#4caa5c", .sand: "#ffe399", .green: "#a8f088",
        .wood: "#c4874e", .bounce: "#ff6b8b", .ice: "#b5def3", .snow: "#ffffff",
        .roof: "#8a8ea3", .turf: "#7be06a", .carpet: "#e0734f", .counter: "#f4f1ea",
        .rock: "#6a5866", .ash: "#9a8183", .moon: "#aeabbd", .dust: "#8c889c",
        .metal: "#b4bccc", .rug: "#6fd0a8", .floor: "#b77a4b", .oob: "#4caa5c",
    ]
    static func of(_ s: Surface) -> String { hex[s] ?? "#78db6a" }
    /// The world's own tint, where it has one: Red Rock's desert is red sand, not moon dust.
    static func of(_ s: Surface, in th: Theme) -> String { th.id == "redrock" && s == .dust ? "#e0a070" : of(s) }
    /// The chosen look (cartoon + clay blend): outline ink and the extra grass tones.
    static let ink = "#2b2541"
    static let firstCut = "#62c066"
    static let fringe = "#94e47a"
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

    // MARK: cup

    /// Ground squares whose centre is this close to the cup are left out of the terrain.
    nonisolated static let cupGap = 2.2
    /// The cup's opening and depth (in the drawn world; the ball is drawn at about 0.28 radius).
    static let cupRadius: Float = 0.7, cupDepth: Float = 0.8

    /// A round patch of green around the cup with the hole cut out, covering the terrain's gap.
    /// A slightly darker ring sits right at the lip, like a freshly cut cup.
    static func cupApron(_ H: Hole) -> Entity {
        let e = Entity()
        let green = UIColor(hex: SurfaceColor.of(H.theme.green))
        func band(_ r0: Float, _ r1: Float, _ rings: Int, _ c: UIColor) {
            let seg = 48
            var pos: [SIMD3<Float>] = [], nrm: [SIMD3<Float>] = [], idx: [UInt32] = []
            for k in 0...rings {
                let r = r0 + (r1 - r0) * Float(k) / Float(rings)
                for i in 0...seg {
                    let a = Float(i) / Float(seg) * 2 * .pi
                    let x = H.cup.x + Double(sin(a) * r), z = H.cup.z + Double(cos(a) * r)
                    pos.append([Float(x), Float(H.height(x, z)) + 0.015, Float(z)])
                    nrm.append([0, 1, 0])
                }
            }
            for k in 0..<rings {
                for i in 0..<seg {
                    let a = UInt32(k * (seg + 1) + i), b = a + 1, c = a + UInt32(seg + 1), d = c + 1
                    let n = simd_cross(pos[Int(b)] - pos[Int(a)], pos[Int(c)] - pos[Int(a)])
                    if n.y >= 0 { idx += [a, b, c, b, d, c] } else { idx += [a, c, b, b, c, d] }
                }
            }
            var desc = MeshDescriptor(name: "apron")
            desc.positions = MeshBuffers.Positions(pos)
            desc.normals = MeshBuffers.Normals(nrm)
            desc.primitives = .triangles(idx)
            if let m = try? MeshResource.generate(from: [desc]) { e.addChild(ModelEntity(mesh: m, materials: [matte(c)])) }
        }
        band(cupRadius, cupRadius + 0.22, 1, green.mixed(with: UIColor(hex: "#2b2541"), 0.18))
        band(cupRadius + 0.22, Float(cupGap + 1.6), 6, green)
        return e
    }

    /// The inside of the cup: a white liner at the top, walls that darken as they go down, and a floor.
    static func cupWell(_ H: Hole) -> Entity {
        let e = Entity()
        let top = Float(H.cup.y) + 0.015, r = cupRadius, seg = 40
        func tube(_ y0: Float, _ y1: Float, _ c0: UIColor, _ c1: UIColor, steps: Int) {
            for s in 0..<steps {
                let a0 = y0 + (y1 - y0) * Float(s) / Float(steps), a1 = y0 + (y1 - y0) * Float(s + 1) / Float(steps)
                var pos: [SIMD3<Float>] = [], nrm: [SIMD3<Float>] = [], idx: [UInt32] = []
                for i in 0...seg {
                    let a = Float(i) / Float(seg) * 2 * .pi, sx = sin(a), cz = cos(a)
                    pos.append([sx * r, a0, cz * r]); pos.append([sx * r, a1, cz * r])
                    nrm += [[-sx, 0, -cz], [-sx, 0, -cz]]   // facing in, toward the middle
                }
                for i in 0..<seg {
                    let p = UInt32(i * 2), q = p + 1, n = p + 2, m = p + 3
                    idx += [p, n, q, q, n, m, p, q, n, q, m, n]   // both sides, so it shows whichever way it's wound
                }
                var desc = MeshDescriptor(name: "cupwall")
                desc.positions = MeshBuffers.Positions(pos)
                desc.normals = MeshBuffers.Normals(nrm)
                desc.primitives = .triangles(idx)
                let k = CGFloat(s) / CGFloat(max(1, steps - 1))
                if let mesh = try? MeshResource.generate(from: [desc]) {
                    let w = ModelEntity(mesh: mesh, materials: [matte(c0.mixed(with: c1, k))])
                    w.position = [Float(H.cup.x), 0, Float(H.cup.z)]
                    e.addChild(w)
                }
            }
        }
        // White plastic liner for the top part, then soil-dark walls getting darker toward the bottom.
        tube(top, top - 0.28, UIColor(hex: "#f4f1e6"), UIColor(hex: "#d9d4c6"), steps: 3)
        tube(top - 0.28, top - cupDepth, UIColor(hex: "#6b5d55"), UIColor(hex: "#2f2830"), steps: 10)
        let floor = ModelEntity(mesh: ringMesh(inner: 0, outer: r, segments: seg), materials: [matte("#2a2430")])
        floor.position = [Float(H.cup.x), top - cupDepth, Float(H.cup.z)]
        e.addChild(floor)
        return e
    }

    // MARK: world

    /// Builds everything that belongs to one hole: ground, water, props, cup and flag.
    /// `prep` is the slow part, worked out ahead off the main thread (see `prepare`); without it
    /// (or with one for another hole) it is worked out here.
    static func build(_ H: Hole, prep: Prep? = nil) -> (world: Entity, pole: Entity, flag: Entity, props: [Entity], shells: [Entity]) {
        let p = prep.flatMap { $0.hole === H ? $0 : nil } ?? prepare(H)
        let th = H.theme
        let world = Entity()
        world.name = "world"
        let D = dir(H.tee, H.cup)

        world.addChild(sky(th))

        if th.kind == .terrain {
            if let ground = p.ground.flatMap(groundEntity) { world.addChild(ground) }
            // Real courses sit on real ground that can drop well below the tee: keep the endless ground plane under it.
            let baseY: Double = th.sea != nil ? th.sea! - 4 : (th.id == "house" ? -0.8 : min(-6, (H.dem?.lowest ?? 0) - 6))
            // Real courses: same as the unmapped ground; by the ocean, open sea all round.
            let baseColor = th.sea != nil ? "#e8c98a" : (th.id == "house" ? "#b77a4b"
                : (th.id == "coast" ? "#2a7fa8"
                : (!H.shapes.isEmpty && ["wasatch", "lowcountry"].contains(th.id) ? "#3f9450" : SurfaceColor.of(th.oob, in: th))))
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
        let ws = p.waters
        for w in ws { if let m = waterMesh(w) { world.addChild(m) } }
        for b in H.bands where b.kind != .void {
            let lava = b.kind == .lava
            let m = ModelEntity(mesh: .generateBox(width: Float((H.fairwayHalfWidth + 60) * 2), height: 0.1, depth: Float(b.halfWidth * 2 + 6)),
                                materials: [lava ? glow("#ff6a2b") : matte("#36a9e6")])
            m.orientation = simd_quatf(angle: Float(atan2(b.tx, b.tz)), axis: [0, 1, 0])
            world.addChild(at(m, b.x, b.base - 1.2, b.z))
        }

        // Obstacles. Each outline shell is also handed back, so it can be hidden when the camera
        // gets inside it (from inside, a shell would draw as a solid dark wall).
        var shells: [Entity] = []
        for o in H.boxes {
            let g = Entity()
            g.position = SIMD3(Float(o.x), Float(o.y), Float(o.z))
            g.orientation = simd_quatf(angle: Float(o.yaw), axis: [0, 1, 0])
            let main = o.kind == "rock"
                ? ModelEntity(mesh: .generateSphere(radius: Float(o.hx * 1.1)), materials: [matte(o.color)])
                : box(o.hx * 2, o.hy * 2, o.hz * 2, o.color)
            g.addChild(main)
            // Thin ink outline, same as every other object in the Cartoon + Clay look.
            if o.kind != "rock" {
                let t = 0.22
                // Unit shape of half-size 1, scaled to the box plus the outline width.
                let e = hull(.generateBox(width: 2, height: 2, depth: 2), scale: 1)
                e.scale = SIMD3(Float(o.hx + t), Float(o.hy + t), Float(o.hz + t))
                g.addChild(e)
                shells.append(e)
            }
            if o.green {
                let lx = H.cup.x - o.x, lz = H.cup.z - o.z, c = cos(o.yaw), s = sin(o.yaw)
                let gp = cylinder(H.greenRadius, 0.08, SurfaceColor.of(th.green))
                g.addChild(at(gp, lx * c - lz * s, o.hy + 0.04, lx * s + lz * c))
            }
            world.addChild(g)
        }
        var props: [Entity] = []
        for o in H.cylinders where !o.kind.isEmpty {
            let h = o.y1 - o.y0
            let c = at(cylinder(o.r, h, o.color.isEmpty ? "#c4874e" : o.color), o.x, o.y0 + h / 2, o.z)
            let g = Entity()
            g.position = c.position
            c.position = .zero
            g.addChild(c)
            let outline = hull(.generateCylinder(height: 2, radius: 1), scale: 1)
            outline.scale = SIMD3(Float(o.r + 0.22), Float(h / 2 + 0.15), Float(o.r + 0.22))
            g.addChild(outline)
            shells.append(outline)
            world.addChild(g)
            props.append(g)
        }
        for d in H.decor {
            let g = decor(d.kind)
            g.position = SIMD3(Float(d.x), Float(d.y), Float(d.z))
            g.scale = SIMD3(repeating: Float(d.scale))
            world.addChild(g)
            props.append(g)
        }

        if let ink = inkEntity(p.ink) { world.addChild(ink) }
        if let v = p.vista {
            // Real courses: the real land, sea and buildings all round, in place of the made-up hills.
            for e in vistaEntities(v) { world.addChild(e) }
        } else {
            backdrop(H, world: world, D: D)
        }

        // Cup, pin and flag.
        if th.kind == .terrain {
            world.addChild(cupApron(H))
            world.addChild(cupWell(H))
        } else {
            // Raised greens are solid blocks, so their cup stays a flat disc.
            let cup = ModelEntity(mesh: .generateCylinder(height: 0.06, radius: 0.85), materials: [matte("#f4f1e6")])
            world.addChild(at(cup, H.cup.x, H.cup.y + 0.1, H.cup.z))
            let hole = ModelEntity(mesh: .generateCylinder(height: 0.08, radius: 0.7), materials: [bright(UIColor(hex: "#3a3150"))])
            world.addChild(at(hole, H.cup.x, H.cup.y + 0.12, H.cup.z))
        }
        let pole = at(cylinder(0.12, 9, "#ffffff"), H.cup.x, H.cup.y + 4.5, H.cup.z)
        world.addChild(pole)
        let flag = Entity()
        // Very dark flags (Pirate Cove's black) read as a hole in the picture; soften to charcoal.
        let flagHex = th.flagColor.lowercased() == "#111111" ? "#3d3652" : th.flagColor
        let cloth = box(3.6, 2.4, 0.08, flagHex)
        let clothLine = hull(.generateBox(width: 2, height: 2, depth: 2), scale: 1)
        clothLine.scale = [1.8 + 0.15, 1.2 + 0.15, 0.04 + 0.12]
        cloth.addChild(clothLine)
        cloth.position = [1.8, -1.2, 0]
        flag.addChild(cloth)
        flag.position = SIMD3(Float(H.cup.x), Float(H.cup.y + 9), Float(H.cup.z))
        flag.orientation = simd_quatf(angle: Float(atan2(H.wind.x, H.wind.z) - .pi / 2), axis: [0, 1, 0])
        world.addChild(flag)

        // Tee peg: the ball sits up on it for the tee shot (SceneRig lifts the drawn ball to match).
        let peg = Entity()
        let stem = ModelEntity(mesh: .generateCylinder(height: 0.42, radius: 0.05), materials: [matte("#ffffff")])
        stem.position = [0, 0.1, 0]
        let cup = ModelEntity(mesh: .generateCone(height: 0.12, radius: 0.13), materials: [matte("#ffffff")])
        cup.orientation = simd_quatf(angle: .pi, axis: [1, 0, 0])
        cup.position = [0, 0.27, 0]
        peg.addChild(stem)
        peg.addChild(cup)
        world.addChild(at(peg, H.tee.x, H.tee.y, H.tee.z))
        return (world, pole, flag, props, shells)
    }

    nonisolated static func dir(_ a: Vec3, _ b: Vec3) -> (x: Double, z: Double) {
        let dx = b.x - a.x, dz = b.z - a.z, l = hypot(dx, dz)
        return l > 0 ? (dx / l, dz / l) : (0, 1)
    }

    /// Where the ground's grid points are, and the ground's height as drawn: flat triangles between
    /// those points, which on a steep bank is not quite `Hole.height`.
    struct Grid {
        let H: Hole
        let D, Rt: (x: Double, z: Double)
        let U, v0, v1: Double
        let nu, nv: Int

        init(_ H: Hole) {
            self.H = H
            let D = dir(H.tee, H.cup), Rt = (x: -D.z, z: D.x)   // the same axes build() uses
            self.D = D; self.Rt = Rt
            if H.shapes.isEmpty {
                U = H.path.reduce(40.0) { max($0, abs($1.x * Rt.x + $1.z * Rt.z) + H.fairwayHalfWidth + 60) }
                v0 = -60; v1 = hypot(H.cup.x, H.cup.z) + 60
            } else {
                // Real courses: exactly the box the map was clipped to, so no outline, pond or tree sits past the ground.
                U = H.path.reduce(0.0) { max($0, abs($1.x * Rt.x + $1.z * Rt.z)) } + RealCourses.side
                v0 = -RealCourses.back
                v1 = H.path.reduce(0.0) { max($0, $1.x * D.x + $1.z * D.z) } + RealCourses.past
            }
            nu = min(220, Int(U.rounded(.up))); nv = min(320, Int(((v1 - v0) / 2).rounded(.up)))
        }

        func height(_ x: Double, _ z: Double) -> Double {
            let fi = (x * Rt.x + z * Rt.z + U) / (2 * U) * Double(nu), fj = (x * D.x + z * D.z - v0) / (v1 - v0) * Double(nv)
            let i = fi.rounded(.down), j = fj.rounded(.down), s = fi - i, t = fj - j
            func at(_ i: Double, _ j: Double) -> Double {
                let u = -U + 2 * U * i / Double(nu), v = v0 + (v1 - v0) * j / Double(nv)
                return H.height(D.x * v + Rt.x * u, D.z * v + Rt.z * u)
            }
            let b = at(i + 1, j), c = at(i, j + 1)
            if s + t <= 1 { let a = at(i, j); return a + (b - a) * s + (c - a) * t }
            let d = at(i + 1, j + 1)
            return d + (c - d) * (1 - s) + (b - d) * (1 - t)
        }
    }

    /// The ground's mesh, from the data `ground(_:)` worked out.
    static func groundEntity(_ g: Ground) -> ModelEntity? {
        switch g {
        case let .tiles(pos, nrm, idx, faceMat, colors):
            var desc = MeshDescriptor(name: "terrain")
            desc.positions = MeshBuffers.Positions(pos)
            desc.normals = MeshBuffers.Normals(nrm)
            desc.primitives = .triangles(idx)
            desc.materials = .perFace(faceMat)
            guard let mesh = try? MeshResource.generate(from: [desc]) else { return nil }
            return ModelEntity(mesh: mesh, materials: colors.map { c in
                matte(c.stripe ? UIColor(hex: c.hex).mixed(with: .white, 0.13) : UIColor(hex: c.hex))
            })
        case let .picture(pos, nrm, uv, idx, image):
            guard let tex = try? TextureResource(image: image, options: .init(semantic: .color, mipmapsMode: .allocateAndGenerateAll)) else { return nil }
            var desc = MeshDescriptor(name: "terrain")
            desc.positions = MeshBuffers.Positions(pos)
            desc.normals = MeshBuffers.Normals(nrm)
            desc.textureCoordinates = MeshBuffers.TextureCoordinates(uv)
            desc.primitives = .triangles(idx)
            guard let mesh = try? MeshResource.generate(from: [desc]) else { return nil }
            var m = SimpleMaterial(color: .white, roughness: 1, isMetallic: false)
            m.color = .init(tint: .white, texture: .init(tex))
            return ModelEntity(mesh: mesh, materials: [m])
        }
    }

    /// Colour of one kind of mapped ground on a real course.
    nonisolated static func realColor(_ k: RealShape.Kind, _ th: Theme, whiteSand: Bool = false) -> String {
        switch k {
        // Real courses: a calmer fairway than Dimple's lime, so the brighter green stands out on it.
        case .green: return "#9ee68a"
        case .tee, .fairway: return "#6fbf5c"
        case .bunker: return whiteSand ? "#f4f2ea" : SurfaceColor.of(th.bunker ?? th.rough, in: th)
        case .water: return "#2d6f9a"
        case .rough: return SurfaceColor.of(th.rough, in: th)
        case .woods: return "#469a52"
        case .scrub: return th.id == "redrock" ? "#b9a066" : "#5aa458"
        case .rock: return "#4a4146"
        }
    }

    /// Colours for the ground seen in aerial photos, softened to sit under the mapped outlines.
    nonisolated static func coverColor(_ k: RealCover.Kind, _ th: Theme) -> String {
        let red = th.id == "redrock"
        if th.id == "coast" {   // the sea is "none": the height map has it flat at sea level
            switch k {
            case .none: return "#2a7fa8"
            case .grass: return "#5bb05e"
            case .dryGrass: return "#a3a865"
            case .trees: return "#2f7a45"
            case .desert: return "#efe3c4"
            case .redDirt: return "#c9774c"
            case .rock: return "#5a5552"
            case .houses: return "#a9ad9c"
            }
        }
        if th.id == "lowcountry" {
            switch k {
            case .none, .grass: return "#5fb860"
            case .dryGrass: return "#8fa858"
            case .trees: return "#2f7a40"
            case .desert: return "#ece2c2"
            case .redDirt: return "#c9774c"
            case .rock: return "#4a4a40"
            case .houses: return "#9fae98"
            }
        }
        switch k {
        case .none: return red ? SurfaceColor.of(th.oob, in: th) : "#3f9450"
        case .grass: return "#5bb05e"
        case .dryGrass: return red ? "#b5a56c" : "#6f9a52"
        case .trees: return "#3f8a4a"
        case .desert: return red ? SurfaceColor.of(th.oob, in: th) : "#c8b98e"
        case .redDirt: return "#c9774c"
        case .rock: return "#4a4146"
        case .houses: return red ? "#cdb9a0" : "#8fa489"
        }
    }

    /// The aerial-photo cover as a small picture, one pixel a cell, far end (largest z) in the first row.
    nonisolated static func coverImage(_ cv: RealCover, _ th: Theme) -> CGImage? {
        var lut: [RealCover.Kind: (UInt8, UInt8, UInt8)] = [:]
        for k in [RealCover.Kind.none, .grass, .dryGrass, .trees, .desert, .redDirt, .rock, .houses] {
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            UIColor(hex: coverColor(k, th)).getRed(&r, green: &g, blue: &b, alpha: &a)
            lut[k] = (UInt8(r * 255), UInt8(g * 255), UInt8(b * 255))
        }
        // Smooth patches, not squares: each class gets a soft weight field (its share of a blurred 3x3
        // neighbourhood), read between cell centres bilinearly; a pixel takes the heaviest class, blended with the
        // runner-up right at the boundary for clean, curved edges.
        let s = 6, W = cv.nx * s, Hh = cv.nz * s, nk = 8, nx = cv.nx, nz = cv.nz
        var wgt = [Float](repeating: 0, count: nx * nz * nk)
        let kern: [Float] = [1, 2, 1, 2, 4, 2, 1, 2, 1]
        for j in 0..<nz {
            for i in 0..<nx {
                for dj in -1...1 {
                    for di in -1...1 {
                        let k = Int(cv.kinds[min(max(j + dj, 0), nz - 1) * nx + min(max(i + di, 0), nx - 1)].rawValue)
                        wgt[(j * nx + i) * nk + k] += kern[(dj + 1) * 3 + di + 1] / 16
                    }
                }
            }
        }
        let cols = (0..<nk).map { lut[RealCover.Kind(rawValue: UInt8($0))!]! }
        var px = [UInt8](repeating: 255, count: W * Hh * 4)
        for y in 0..<Hh {
            let fj = (Double(y) + 0.5) / Double(s) - 0.5
            let j0 = min(max(Int(fj.rounded(.down)), 0), nz - 1), j1 = min(j0 + 1, nz - 1)
            let tj = Float(min(max(fj - Double(j0), 0), 1))
            let row = Hh - 1 - y
            for x in 0..<W {
                let fi = (Double(x) + 0.5) / Double(s) - 0.5
                let i0 = min(max(Int(fi.rounded(.down)), 0), nx - 1), i1 = min(i0 + 1, nx - 1)
                let ti = Float(min(max(fi - Double(i0), 0), 1))
                let a = (j0 * nx + i0) * nk, b = (j0 * nx + i1) * nk, c = (j1 * nx + i0) * nk, d = (j1 * nx + i1) * nk
                var best = 0, second = 0, wb: Float = -1, ws: Float = -1
                for k in 0..<nk {
                    let v = (wgt[a + k] * (1 - ti) + wgt[b + k] * ti) * (1 - tj) + (wgt[c + k] * (1 - ti) + wgt[d + k] * ti) * tj
                    if v > wb { second = best; ws = wb; best = k; wb = v } else if v > ws { second = k; ws = v }
                }
                // Within a thin band at the boundary, mix towards the runner-up (half and half right on it).
                let m = ws > 0 ? max(0, 0.5 - (wb - ws) / 0.12) : 0
                let p = cols[best], q = cols[second], o = (row * W + x) * 4
                px[o] = UInt8(Float(p.0) * (1 - m) + Float(q.0) * m)
                px[o + 1] = UInt8(Float(p.1) * (1 - m) + Float(q.1) * m)
                px[o + 2] = UInt8(Float(p.2) * (1 - m) + Float(q.2) * m)
            }
        }
        guard let prov = CGDataProvider(data: Data(px) as CFData) else { return nil }
        return CGImage(width: W, height: Hh, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: W * 4,
                       space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                       provider: prov, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    /// Ground for a real course: a picture of the mapped ground, laid over the same grid of heights
    /// so edges follow the real outlines instead of the grid's squares. Runs off the main thread.
    nonisolated static func groundPicture(_ H: Hole, grid: Grid) -> CGImage? {
        let th = H.theme
        let D = grid.D, Rt = grid.Rt, U = grid.U, v0 = grid.v0, v1 = grid.v1
        // About 3.5 pixels a yard, within texture limits.
        let ppy = min(3.5, 4096 / (v1 - v0), 3072 / (2 * U))   // sharper ground near the camera; fits phone texture limits
        let W = Int((2 * U * ppy).rounded()), Hp = Int(((v1 - v0) * ppy).rounded())
        let space = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(data: nil, width: W, height: Hp, bitsPerComponent: 8, bytesPerRow: W * 4, space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        // Outside the mapped ground: a shade darker than rough on grass worlds, desert on Red Rock.
        let outside = th.id == "redrock" ? SurfaceColor.of(th.oob, in: th) : "#3f9450"
        ctx.setFillColor(UIColor(hex: outside).cgColor)
        ctx.fill(CGRect(x: 0, y: 0, width: W, height: Hp))
        // World (x, z) to picture pixels: across the hole (u) to x, along it (v) to y.
        let sx = Double(W) / (2 * U), sy = Double(Hp) / (v1 - v0)
        ctx.saveGState()
        let toPicture = CGAffineTransform(a: Rt.x * sx, b: D.x * sy, c: Rt.z * sx, d: D.z * sy, tx: U * sx, ty: -v0 * sy)
        ctx.concatenate(toPicture)
        // The real ground from the aerial photo underneath it all, where the course has its surroundings.
        let photo = drawNearPhoto(H, in: ctx)
        // Under the outlines: the ground as the aerial photos show it (grass, desert, rock, houses), one pixel a
        // cell, smoothed as it's stretched. Its first row is the far end (largest z), as CoreGraphics draws images.
        if let cv = H.cover, let cimg = coverImage(cv, th) {
            ctx.interpolationQuality = .high
            ctx.draw(cimg, in: CGRect(x: cv.x0, y: cv.z0, width: cv.step * Double(cv.nx), height: cv.step * Double(cv.nz)))
        }
        func path(_ rings: [[(x: Double, z: Double)]]) -> CGPath {
            let p = CGMutablePath()
            for pts in rings {
                p.addLines(between: pts.map { CGPoint(x: $0.x, y: $0.z) })
                p.closeSubpath()
            }
            return p
        }
        // Lowest priority first, so the top outline wins where they overlap (same order as the rules).
        for sh in H.shapes.reversed() {
            ctx.addPath(path(sh.rings))
            ctx.setFillColor(UIColor(hex: realColor(sh.kind, th, whiteSand: H.whiteSand)).cgColor)
            ctx.fillPath(using: .evenOdd)
            if sh.kind == .fairway {
                // Mown stripes across the hole every 11 yards, clipped to the fairway.
                ctx.saveGState()
                ctx.addPath(path(sh.rings)); ctx.clip(using: .evenOdd)
                ctx.setFillColor(UIColor(hex: realColor(.fairway, th)).mixed(with: .white, 0.06).cgColor)
                var v = (v0 / 22).rounded(.down) * 22 + 11
                while v < v1 {
                    let a = (x: D.x * v + Rt.x * -U, z: D.z * v + Rt.z * -U), b = (x: D.x * v + Rt.x * U, z: D.z * v + Rt.z * U)
                    let c = (x: b.x + D.x * 11, z: b.z + D.z * 11), d = (x: a.x + D.x * 11, z: a.z + D.z * 11)
                    ctx.addPath(path([[a, b, c, d]])); ctx.fillPath()
                    v += 22
                }
                ctx.restoreGState()
            }
        }
        // Lava fields: broken black rock with tan desert and small shrubs between the rocks, not one flat colour.
        var lr = SeededRandom(seed: UInt32(7))
        var gx = -U
        while gx < U {
            var gv = v0
            while gv < v1 {
                let x = D.x * gv + Rt.x * gx + (lr.next() - 0.5) * 1.6, z = D.z * gv + Rt.z * gx + (lr.next() - 0.5) * 1.6
                let roll = lr.next(), size = 0.35 + lr.next() * 0.6, turn = lr.next() * 6.3
                if roll < 0.7 && H.surface(x, z) == .rock {
                    // Angular chips: black rock, tan desert between the rocks, the odd olive shrub.
                    let hex = roll < 0.38 ? "#231e22" : (roll < 0.58 ? "#8f785c" : "#56603a")
                    ctx.setFillColor(UIColor(hex: hex).cgColor)
                    let n = 3 + Int(lr.next() * 3)
                    let pts = (0..<n).map { k -> CGPoint in
                        let a = turn + Double(k) / Double(n) * 6.283, rr = size * (0.6 + lr.next() * 0.6)
                        return CGPoint(x: x + cos(a) * rr, y: z + sin(a) * rr)
                    }
                    ctx.addLines(between: pts); ctx.closePath(); ctx.fillPath()
                }
                gv += 1.6
            }
            gx += 1.6
        }
        // Cart paths.
        if !H.cartPaths.isEmpty {
            // Narrow and soft, so a path near the tee doesn't shout from the tee camera.
            ctx.setStrokeColor(UIColor(hex: th.id == "redrock" ? "#d8c7ad" : "#cfcbbd").withAlphaComponent(0.55).cgColor)
            ctx.setLineWidth(1.2); ctx.setLineCap(.round); ctx.setLineJoin(.round)
            for p in H.cartPaths {
                ctx.addLines(between: p.map { CGPoint(x: $0.x, y: $0.z) })
                ctx.strokePath()
            }
        }
        ctx.restoreGState()
        // Fade the picture's edges into the real ground beyond (the aerial photo the surroundings carry on with),
        // or else into the endless ground, so the drawn box has no hard straight edge.
        let fade = 18 * ppy, edge = UIColor(hex: outside)
        if photo, let mask = edgeMask(W, Hp, fade: 26 * ppy) {
            ctx.saveGState()
            ctx.clip(to: CGRect(x: 0, y: 0, width: W, height: Hp), mask: mask)
            ctx.concatenate(toPicture)
            _ = drawNearPhoto(H, in: ctx)
            ctx.restoreGState()
        } else if let grad = CGGradient(colorsSpace: space, colors: [edge.cgColor, edge.withAlphaComponent(0).cgColor] as CFArray, locations: [0, 1]) {
            let w = Double(W), h = Double(Hp)
            for (a, b) in [((0.0, 0.0), (0.0, fade)), ((0.0, h), (0.0, h - fade)), ((0.0, 0.0), (fade, 0.0)), ((w, 0.0), (w - fade, 0.0))] {
                ctx.drawLinearGradient(grad, start: CGPoint(x: a.0, y: a.1), end: CGPoint(x: b.0, y: b.1), options: [])
            }
        }
        return ctx.makeImage()
    }

    /// A grey mask, white at the picture's edges and black a `fade` in: what shows the photo through.
    nonisolated static func edgeMask(_ W: Int, _ H: Int, fade: Double) -> CGImage? {
        let gray = CGColorSpaceCreateDeviceGray()
        guard let ctx = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W, space: gray,
                                  bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        ctx.setFillColor(gray: 0, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))
        guard let grad = CGGradient(colorsSpace: gray, colors: [CGColor(gray: 1, alpha: 1), CGColor(gray: 0, alpha: 1)] as CFArray,
                                    locations: [0, 1]) else { return nil }
        let w = Double(W), h = Double(H)
        ctx.setBlendMode(.lighten)
        for (a, b) in [((0.0, 0.0), (0.0, fade)), ((0.0, h), (0.0, h - fade)), ((0.0, 0.0), (fade, 0.0)), ((w, 0.0), (w - fade, 0.0))] {
            ctx.drawLinearGradient(grad, start: CGPoint(x: a.0, y: a.1), end: CGPoint(x: b.0, y: b.1), options: [])
        }
        return ctx.makeImage()
    }

    // MARK: cartoon outlines

    /// All the ink outlines, from the mesh `inkMesh(_:ws:)` worked out.
    static func inkEntity(_ m: InkMesh) -> ModelEntity? {
        guard !m.positions.isEmpty else { return nil }
        var d = MeshDescriptor(name: "ink")
        d.positions = MeshBuffers.Positions(m.positions)
        d.primitives = .triangles(m.indices)
        guard let mesh = try? MeshResource.generate(from: [d]) else { return nil }
        return ModelEntity(mesh: mesh, materials: [bright(UIColor(hex: SurfaceColor.ink))])
    }

    // MARK: water

    /// Each pond's water level, as the rules have it.
    nonisolated static func pondLevels(_ H: Hole) -> [Double] {
        // Follows the rules: from course day 20 DivotCore gives touching ponds one level (Hole.joinPonds),
        // so the drawing never shows dry-looking bank that still counts as water.
        H.ponds.map { $0.base - 1 }
    }

    /// One pond's water: its level and, for each direction, how far out the ground stays below it.
    struct Water {
        let x, z, level: Double
        let shore: [Double]
        func radius(_ a: Double) -> Double {
            let n = Double(shore.count), f = (a / (2 * .pi) * n).truncatingRemainder(dividingBy: n), k = (f + n).truncatingRemainder(dividingBy: n)
            let i = Int(k), t = k - Double(i)
            return shore[i] * (1 - t) + shore[(i + 1) % shore.count] * t
        }
        func contains(_ px: Double, _ pz: Double, inset: Double) -> Bool {
            hypot(px - x, pz - z) < radius(atan2(px - x, pz - z)) - inset
        }
        func edge(_ out: Double) -> [(x: Double, z: Double)] {
            shore.indices.map { k in
                let a = Double(k) / Double(shore.count) * 2 * .pi
                return (x + sin(a) * (shore[k] + out), z + cos(a) * (shore[k] + out))
            }
        }
    }

    nonisolated static func waters(_ H: Hole) -> [Water] {
        let levels = pondLevels(H), grid = Grid(H), n = 240
        return H.ponds.enumerated().map { i, p in
            let level = levels[i]
            let shore: [Double] = (0..<n).map { k in
                let a = Double(k) / Double(n) * 2 * .pi
                // Walk out in half-yard steps, then narrow the crossing down (same edge, far fewer height lookups).
                let sx = sin(a), cz = cos(a), lim = p.r + 4
                func wet(_ d: Double) -> Bool { grid.height(p.x + sx * d, p.z + cz * d) < level }
                if !wet(0) { return 0 }
                var d = 0.0
                while d < lim && wet(min(d + 0.5, lim)) { d += 0.5 }
                if d >= lim { return lim }
                var lo = d, hi = min(d + 0.5, lim)
                for _ in 0..<5 { let m = (lo + hi) / 2; if wet(m) { lo = m } else { hi = m } }
                return lo
            }
            // Smooth out the corners of the ground's grid so the edge reads as one soft curve.
            let soft = (0..<n).map { k in (-4...4).reduce(0.0) { $0 + shore[(k + $1 + n) % n] * Double(5 - abs($1)) } / 25 }
            return Water(x: p.x, z: p.z, level: level, shore: soft)
        }
    }

    /// A flat fan of water that reaches just under the banks, so the ground hides its edge.
    static func waterMesh(_ w: Water) -> ModelEntity? {
        var pos: [SIMD3<Float>] = [SIMD3(Float(w.x), Float(w.level), Float(w.z))], idx: [UInt32] = []
        for p in w.edge(0.2) { pos.append(SIMD3(Float(p.x), Float(w.level), Float(p.z))) }
        let n = UInt32(w.shore.count)
        for k in 0..<n {
            let a = k + 1, b = (k + 1) % n + 1
            idx += [0, a, b, 0, b, a]   // both sides
        }
        var d = MeshDescriptor(name: "water")
        d.positions = MeshBuffers.Positions(pos)
        d.normals = MeshBuffers.Normals(Array(repeating: SIMD3<Float>(0, 1, 0), count: pos.count))
        d.primitives = .triangles(idx)
        guard let mesh = try? MeshResource.generate(from: [d]) else { return nil }
        return ModelEntity(mesh: mesh, materials: [matte("#3fb2f2")])
    }

    /// An inverted-hull outline: a slightly bigger copy, drawn inside-out in ink.
    static func hull(_ mesh: MeshResource, scale: Float = 1.08) -> ModelEntity {
        var m = bright(UIColor(hex: SurfaceColor.ink))
        m.faceCulling = .front
        let e = ModelEntity(mesh: mesh, materials: [m])
        e.scale = SIMD3(repeating: scale)
        return e
    }

    /// The props drawn as one shared model each (see PropMesh): every tree of a kind is a clone of the same mesh
    /// and materials, two draw calls at most (painted body and ink outline) instead of one per piece.
    private static var propModelCache: [String: ModelEntity]?
    private static var propModels: [String: ModelEntity] {
        if let c = propModelCache { return c }
        let (pal, meshes) = propMeshes()
        let tex = paletteTexture(pal)
        let c = meshes.compactMapValues { propModel($0, palette: tex) }
        propModelCache = c
        return c
    }

    /// Each prop kind's pieces, the same shapes, sizes, places and colours as the separate entities they replace.
    nonisolated static func propMeshes() -> (PropPalette, [String: PropMesh]) {
        var pal = PropPalette()
        var meshes: [String: PropMesh] = [:]
        func make(_ kind: String, _ build: (inout PropMesh) -> Void) { var m = PropMesh(); build(&m); meshes[kind] = m }
        make("tree") { m in
            m.add(.cylinder(r: 0.6, h: 5), at: [0, 2.5, 0], uv: pal.uv("#a8693e"), outline: 1.2)
            for (a, b, c, r) in [(0.0, 7.4, 0.0, 2.9), (-1.7, 5.9, 0.5, 2.2), (1.8, 6.1, -0.4, 2.1)] {
                m.add(.sphere(r: r), at: [a, b, c], uv: pal.uv("#3fb459"), outline: (r + 0.14) / r)
            }
        }
        // A real course's tree: same height as "tree" but a fuller, wider crown, like a mature park tree.
        make("realtree") { m in
            m.add(.cylinder(r: 0.6, h: 5), at: [0, 2.5, 0], uv: pal.uv("#8a5a36"))
            for (a, b, c, r, hex) in [(0.0, 7.6, 0.0, 3.6, "#3a9e50"), (-2.3, 6.0, 0.8, 2.9, "#349148"), (2.3, 6.2, -0.6, 2.8, "#3fa654"), (0.4, 6.0, -2.4, 2.6, "#35964b")] {
                m.add(.sphere(r: r), at: [a, b, c], uv: pal.uv(hex), outline: (r + 0.1) / r)
            }
        }
        make("pine") { m in
            m.add(.cylinder(r: 0.5, h: 2), at: [0, 1, 0], uv: pal.uv("#6b4a2e"))
            for i in 0..<3 {
                m.add(.cone(r: 3 - Double(i) * 0.7, h: 3), at: [0, 3 + Double(i) * 2, 0], uv: pal.uv(i == 2 ? "#ffffff" : "#2f7d5b"))
            }
        }
        make("palm") { m in
            m.add(.cylinder(r: 0.4, h: 7.5), at: [0.4, 3.75, 0], uv: pal.uv("#a8743f"))
            for i in 0..<6 {
                let a = Double(i) / 6 * 2 * .pi
                m.add(.box(w: 4, h: 0.15, d: 1), at: [1 + cos(a) * 1.8, 7.3, sin(a) * 1.8], yaw: -a, roll: -0.35, uv: pal.uv("#3fa34d"))
            }
        }
        make("antenna") { m in
            m.add(.cylinder(r: 0.15, h: 6), at: [0, 3, 0], uv: pal.uv("#cfd3e0"))
            m.add(.sphere(r: 1.4), at: [0, 6, 0], uv: pal.uv("#e8eaf2"))
        }
        make("plant") { m in
            m.add(.cylinder(r: 1.8, h: 3.2), at: [0, 1.6, 0], uv: pal.uv("#d9644a"))
            m.add(.sphere(r: 2.2), at: [0, 5, 0], uv: pal.uv("#4cc35a"))
        }
        return (pal, meshes)
    }

    /// One model from a PropMesh: its painted faces take their colour from the palette texture.
    static func propModel(_ m: PropMesh, palette: TextureResource?) -> ModelEntity? {
        guard !m.isEmpty else { return nil }
        let slots = m.slotsUsed
        var d = MeshDescriptor(name: "prop")
        d.positions = MeshBuffers.Positions(m.positions)
        d.normals = MeshBuffers.Normals(m.normals)
        d.textureCoordinates = MeshBuffers.TextureCoordinates(m.uvs)
        d.primitives = .triangles(m.indices)
        d.materials = .perFace(m.faceSlots.map { s in UInt32(slots.firstIndex { $0.rawValue == s }!) })
        guard let mesh = try? MeshResource.generate(from: [d]) else { return nil }
        let mats: [RealityKit.Material] = slots.map { s in
            switch s {
            case .paint:
                var p = SimpleMaterial(color: .white, roughness: 1, isMetallic: false)
                if let palette { p.color = .init(tint: .white, texture: .init(palette)) }
                return p
            case .white: return bright(.white)
            case .ink:
                var ink = bright(UIColor(hex: SurfaceColor.ink))
                ink.faceCulling = .front   // inside-out, like hull()
                return ink
            }
        }
        return ModelEntity(mesh: mesh, materials: mats)
    }

    /// The palette's swatches as a texture, one 4x4 square per colour. No mipmaps: every face samples the middle of
    /// its own square, so it reads back exactly its colour at any distance.
    static func paletteTexture(_ pal: PropPalette) -> TextureResource? {
        let c = PropPalette.cell, w = PropPalette.width
        guard let ctx = CGContext(data: nil, width: w, height: c, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.setFillColor(UIColor.white.cgColor)
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: c))
        for (k, hex) in pal.hexes.enumerated() {
            ctx.setFillColor(UIColor(hex: hex).cgColor)
            ctx.fill(CGRect(x: k * c, y: 0, width: c, height: c))
        }
        guard let img = ctx.makeImage() else { return nil }
        return try? TextureResource(image: img, options: .init(semantic: .color, mipmapsMode: .none))
    }

    static func decor(_ kind: String) -> Entity {
        if let m = propModels[kind] { return m.clone(recursive: false) }
        let g = Entity()
        switch kind {
        case "lavarock":
            // A low clump of lava boulders: squashed, tilted rounded rocks of a few sizes, not cubes.
            for (x, z, r, sx, sy, sz, yaw, hex) in [(0.0, 0.0, 1.2, 1.25, 0.6, 1.0, 0.3, "#2a2428"), (1.5, 0.7, 0.8, 1.1, 0.7, 0.9, 1.1, "#332c31"),
                                                    (-1.3, -0.6, 0.9, 1.2, 0.55, 0.95, 2.0, "#241f23"), (0.4, -1.4, 0.6, 1.0, 0.65, 1.2, 0.7, "#3a3236")] {
                let b = sphere(r, hex)
                b.scale = SIMD3(Float(sx), Float(sy), Float(sz))
                b.orientation = simd_quatf(angle: Float(yaw), axis: [0, 1, 0]) * simd_quatf(angle: 0.18, axis: [1, 0, 0.5])
                g.addChild(at(b, x, r * sy * 0.45, z))
            }
        case "spire":
            g.addChild(at(cone(2, 7, "#3a2530"), 0, 3, 0))
            let ember = ModelEntity(mesh: .generateCone(height: 1.4, radius: 0.8), materials: [glow("#ff7a2f")])
            g.addChild(at(ember, 0, 6.4, 0))
        default:
            g.addChild(at(box(1, 1, 1, "#888888"), 0, 0.5, 0))
        }
        return g
    }

    /// Distant hills and clouds around the hole, as one model: they never move or fade, so the whole
    /// backdrop draws in two calls (painted and white) instead of one per hill, peak and cloud puff.
    static func backdrop(_ H: Hole, world: Entity, D: (x: Double, z: Double)) {
        var pal = PropPalette()
        let m = backdropMesh(H, palette: &pal)
        if let e = propModel(m, palette: paletteTexture(pal)) {
            e.name = "backdrop"
            world.addChild(e)
        }
    }

    /// The backdrop's pieces: the same shapes, sizes, places and colours, from the same seeded sequence, as
    /// the separate entities they replace.
    nonisolated static func backdropMesh(_ H: Hole, palette pal: inout PropPalette) -> PropMesh {
        let th = H.theme
        var m = PropMesh()
        var r = SeededRandom(seed: UInt32(42 + Int(H.length)))
        let mx = H.cup.x / 2, mz = H.cup.z / 2, Rd = H.length * 0.5 + 300
        func ring(_ n: Int, _ fn: (Double, Double, inout SeededRandom) -> Void) {
            for i in 0..<n {
                let a = Double(i) / Double(n) * .pi * 2 + r.next() * 0.2
                let k1 = 1 + r.next() * 0.3, k2 = 1 + r.next() * 0.3
                fn(mx + sin(a) * Rd * k1, mz + cos(a) * Rd * k2, &r)
            }
        }
        func sphere(_ s: Double) -> PropMesh.Shape { .sphere(r: s, slices: 32, stacks: 18) }
        switch th.id {
        case "coast", "lowcountry":
            // Low wooded hills (Monterey) or a far tree line (Florida), well past the drawn ground.
            let big = th.id == "coast"
            ring(big ? 16 : 28) { x, z, r in
                let s = big ? 70 + r.next() * 90 : 40 + r.next() * 30, k = 1.6 + r.next() * 0.3
                m.add(sphere(s), at: [mx + (x - mx) * k, -s * (big ? 0.62 : 0.8) - 6, mz + (z - mz) * k], uv: pal.uv(th.farColor))
            }
        case "links", "cove":
            ring(18) { x, z, r in
                let s = 60 + r.next() * 80
                m.add(sphere(s), at: [x, -s * 0.55 - (th.sea != nil ? 8 : 0), z], uv: pal.uv(th.farColor))
            }
        case "wasatch":
            // The Wasatch: snow-capped peaks, far off so they sit low on the horizon (about 5 to 10 degrees up).
            // Many overlapping peaks make one continuous range, so some always shows between the score boxes.
            ring(44) { x, z, r in
                let h = 60 + r.next() * 80, k = 2.0 + r.next() * 0.6
                let px = mx + (x - mx) * k, pz = mz + (z - mz) * k
                m.add(.cone(r: h * 1.1, h: h, slices: 24), at: [px, h / 2 - 12, pz], uv: pal.uv(th.farColor))
                m.add(.cone(r: h * 1.1 * 0.32, h: h * 0.32, slices: 24), at: [px, h - 12 - h * 0.16 + 0.4, pz], slot: .white)
            }
        case "redrock":
            // Red mesas: low and layered (a wide base with a narrower cap), out past the course.
            ring(14) { x, z, r in
                let w = 70 + r.next() * 110, h = 18 + r.next() * 26, k = 1.5 + r.next() * 0.4
                let px = mx + (x - mx) * k, pz = mz + (z - mz) * k
                let d = w * (0.45 + r.next() * 0.4), yaw = Double(Float(r.next() * .pi))
                m.add(.box(w: w, h: h, d: d), at: [px, h / 2 - 6, pz], yaw: yaw, uv: pal.uv(th.farColor))
                m.add(.box(w: w * 0.62, h: h * 0.55, d: d * 0.62), at: [px, h - 6 + h * 0.275, pz], yaw: yaw, uv: pal.uv("#d9784f"))
            }
        case "glacier", "lava":
            ring(14) { x, z, r in
                let h = 120 + r.next() * 160
                m.add(.cone(r: h * 0.7, h: h, slices: 24), at: [x, h / 2 - 10, z], uv: pal.uv(th.farColor))
            }
        case "moon":
            ring(14) { x, z, r in
                let s = 70 + r.next() * 70
                m.add(sphere(s), at: [x, -s * 0.6, z], uv: pal.uv(th.farColor))
            }
        case "city":
            ring(36) { x, z, r in
                let h = 100 + r.next() * 200, w = 30 + r.next() * 30
                m.add(.box(w: w, h: h, d: w), at: [x, (th.floorY ?? -70) + h / 2, z],
                      uv: pal.uv(["#c9647a", "#8f6aa8", "#6b5b95", "#a65a8a"][Int(r.next() * 4)]))
            }
        default:
            break
        }
        if ["links", "glacier", "cove", "city", "wasatch", "redrock", "coast", "lowcountry"].contains(th.id) {
            for _ in 0..<12 {
                var puffs: [(r: Double, x: Double, y: Double, z: Double)] = []
                for k in 0..<4 { puffs.append((8 + r.next() * 8, Double(k) * 12 - 18, r.next() * 5, r.next() * 6)) }
                let a = r.next() * .pi * 2, d = 200 + r.next() * 400
                let cx = mx + sin(a) * d, cy = 90 + r.next() * 60, cz = mz + cos(a) * d
                for p in puffs { m.add(.sphere(r: p.r, slices: 16, stacks: 10), at: [cx + p.x, cy + p.y, cz + p.z], slot: .white) }
            }
        }
        return m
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
