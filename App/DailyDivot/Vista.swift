import Foundation
import CoreGraphics
import ImageIO
import UIKit
import RealityKit
import simd
import DivotCore

/// A real course's real surroundings, from tools/vistas.py: the land for a few km round the course (near)
/// and for about 24 km out (far), each with an aerial photo, plus the buildings near the holes.
/// Everything is in the course's real yards (x east, z north) and metres above sea level; a hole's
/// `RealPlacement` turns it into the hole's game frame.
final class Vista: @unchecked Sendable {   // @unchecked: loaded once, never changed after
    struct Grid {
        let x0, z0, step: Double
        let nx, nz: Int
        let metres: [Float]
        let photo: CGImage

        func at(_ i: Int, _ j: Int) -> Double { Double(metres[j * nx + i]) }

        /// Height (metres) at a course point, bilinear, clamped at the edges.
        func height(_ x: Double, _ z: Double) -> Double {
            let fi = min(max((x - x0) / step, 0), Double(nx - 1) - 0.001), fj = min(max((z - z0) / step, 0), Double(nz - 1) - 0.001)
            let i = Int(fi), j = Int(fj), s = fi - Double(i), t = fj - Double(j)
            return (at(i, j) * (1 - s) + at(i + 1, j) * s) * (1 - t) + (at(i, j + 1) * (1 - s) + at(i + 1, j + 1) * s) * t
        }

        var x1: Double { x0 + step * Double(nx - 1) }
        var z1: Double { z0 + step * Double(nz - 1) }
    }

    struct Building {
        let metres: Double
        let ring: [(x: Double, z: Double)]
    }

    let near: Grid
    let far: Grid
    let buildings: [Building]

    private init(near: Grid, far: Grid, buildings: [Building]) {
        self.near = near; self.far = far; self.buildings = buildings
    }

    nonisolated(unsafe) private static var cache: [String: Vista?] = [:]
    private static let lock = NSLock()

    /// The course's surroundings (loaded once), or nil if the app has none for it.
    static func forCourse(_ key: String) -> Vista? {
        lock.lock(); defer { lock.unlock() }
        if let v = cache[key] { return v }
        let v = load(key)
        cache[key] = v
        return v
    }

    private static func load(_ key: String) -> Vista? {
        guard let url = Bundle.main.url(forResource: "vista-\(key)", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        func grid(_ name: String) -> Grid? {
            guard let g = obj[name] as? [String: Any],
                  let x0 = g["x0"] as? Double, let z0 = g["z0"] as? Double, let step = g["step"] as? Double,
                  let nx = g["nx"] as? Int, let nz = g["nz"] as? Int,
                  let b64 = g["heights"] as? String, let raw = Data(base64Encoded: b64), raw.count == nx * nz * 2,
                  let purl = Bundle.main.url(forResource: "vista-\(key)-\(name)", withExtension: "jpg"),
                  let src = CGImageSourceCreateWithURL(purl as CFURL, nil),
                  let photo = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
            var m = [Float](repeating: 0, count: nx * nz)
            raw.withUnsafeBytes { p in
                for k in 0..<(nx * nz) {
                    m[k] = Float(Int16(littleEndian: p.loadUnaligned(fromByteOffset: k * 2, as: Int16.self))) / 4
                }
            }
            return Grid(x0: x0, z0: z0, step: step, nx: nx, nz: nz, metres: m, photo: photo)
        }
        guard let near = grid("near"), let far = grid("far") else { return nil }
        var bs: [Building] = []
        for b in obj["buildings"] as? [[Double]] ?? [] where b.count >= 7 {
            var ring: [(x: Double, z: Double)] = []
            var k = 1
            while k + 1 < b.count { ring.append((b[k], b[k + 1])); k += 2 }
            bs.append(Building(metres: b[0], ring: ring))
        }
        return Vista(near: near, far: far, buildings: bs)
    }
}

extension WorldBuilder {
    /// A textured piece of the surroundings, ready to become a mesh.
    struct VistaMesh: @unchecked Sendable {
        var positions: [SIMD3<Float>] = []
        var normals: [SIMD3<Float>] = []
        var uvs: [SIMD2<Float>] = []
        var indices: [UInt32] = []
        let image: CGImage
    }

    /// Buildings as one mesh: walls (material 0) and roofs (material 1 and 2).
    struct HouseMesh {
        var positions: [SIMD3<Float>] = []
        var normals: [SIMD3<Float>] = []
        var indices: [UInt32] = []
        var faceMaterials: [UInt32] = []
    }

    struct VistaPrep: @unchecked Sendable {
        let near: VistaMesh?
        let far: VistaMesh?
        let houses: HouseMesh?
    }

    /// Far land is pulled in towards the hole so it fits inside the sky (radius 2600), and lowered by the same
    /// factor, so from the course it stands as high above the horizon as the real thing does.
    nonisolated static func pull(_ p: (x: Double, y: Double, z: Double), centre c: (x: Double, z: Double)) -> SIMD3<Float> {
        let dx = p.x - c.x, dz = p.z - c.z, d = hypot(dx, dz)
        let r0 = 650.0, rMax = 2250.0, L = 3500.0
        guard d > r0 else { return SIMD3(Float(p.x), Float(p.y), Float(p.z)) }
        let k = (r0 + (rMax - r0) * (1 - exp(-(d - r0) / L))) / d
        return SIMD3(Float(c.x + dx * k), Float(p.y * k), Float(c.z + dz * k))
    }

    /// The real surroundings of a real hole, or nil (generated holes, or no data for the course).
    nonisolated static func vistaPrep(_ H: Hole) -> VistaPrep? {
        guard let key = H.realCourseID, let pl = H.placement, let v = Vista.forCourse(key) else { return nil }
        let c = (x: H.cup.x / 2, z: H.cup.z / 2)
        // The hole's own drawn ground (see Grid): the near land leaves it to the hole's ground.
        let m = H.path.reduce(0.0) { max($0, abs($1.x)) }
        let bx = m + RealCourses.side - 6, bz0 = -RealCourses.back + 6
        let bz1 = H.path.reduce(0.0) { max($0, $1.z) } + RealCourses.past - 6
        func inBox(_ p: SIMD3<Float>) -> Bool { abs(Double(p.x)) < bx && Double(p.z) > bz0 && Double(p.z) < bz1 }

        func mesh(_ g: Vista.Grid, drop: (SIMD3<Float>, SIMD3<Float>, SIMD3<Float>, Double, Double) -> Bool, lower: Double) -> VistaMesh {
            var out = VistaMesh(image: g.photo)
            let n = g.nx * g.nz
            out.positions.reserveCapacity(n); out.uvs.reserveCapacity(n)
            for j in 0..<g.nz {
                for i in 0..<g.nx {
                    let x = g.x0 + Double(i) * g.step, z = g.z0 + Double(j) * g.step
                    var p = pl.game(x, z, metres: g.at(i, j))
                    p.y -= lower
                    out.positions.append(pull(p, centre: c))
                    // Photos are north up: their bottom row (v = 0) is the grid's first (southmost) row.
                    out.uvs.append(SIMD2(Float(i) / Float(g.nx - 1), Float(j) / Float(g.nz - 1)))
                }
            }
            out.normals = smoothNormals(out.positions, nu: g.nx - 1, nv: g.nz - 1)
            out.indices.reserveCapacity((g.nx - 1) * (g.nz - 1) * 6)
            for j in 0..<(g.nz - 1) {
                for i in 0..<(g.nx - 1) {
                    let a = UInt32(j * g.nx + i), b = a + 1, cc = a + UInt32(g.nx), d = cc + 1
                    let pa = out.positions[Int(a)], pb = out.positions[Int(b)], pc = out.positions[Int(cc)], pd = out.positions[Int(d)]
                    let cx = g.x0 + (Double(i) + 0.5) * g.step, cz = g.z0 + (Double(j) + 0.5) * g.step
                    if drop(pa, pb, pc, cx, cz) && drop(pd, pb, pc, cx, cz) { continue }
                    // Upward-facing triangles whichever way the course turns the grid.
                    let n1 = simd_cross(pb - pa, pc - pa)
                    if n1.y >= 0 { out.indices += [a, b, cc, b, d, cc] } else { out.indices += [a, cc, b, b, cc, d] }
                }
            }
            return out
        }
        // Near land: everything but the hole's own ground; a touch low, so the hole's ground wins where they meet.
        let near = mesh(v.near, drop: { a, b, c, _, _ in inBox(a) && inBox(b) && inBox(c) }, lower: 0.5)
        // Far land: only past the near land (one far step of overlap), a little lower again.
        let n = v.near, s = v.far.step
        let far = mesh(v.far, drop: { _, _, _, x, z in x > n.x0 + s && x < n.x1 - s && z > n.z0 + s && z < n.z1 - s }, lower: 3)
        return VistaPrep(near: near.indices.isEmpty ? nil : near, far: far.indices.isEmpty ? nil : far,
                         houses: houseMesh(H, v, pl, centre: c))
    }

    /// The buildings nearest the hole, as plain boxes on the real ground (looks only: they don't stop the ball).
    nonisolated static func houseMesh(_ H: Hole, _ v: Vista, _ pl: RealPlacement, centre c: (x: Double, z: Double)) -> HouseMesh? {
        var m = HouseMesh()
        var picked: [(d: Double, b: Vista.Building)] = []
        for b in v.buildings {
            let cx = b.ring.reduce(0) { $0 + $1.x } / Double(b.ring.count), cz = b.ring.reduce(0) { $0 + $1.z } / Double(b.ring.count)
            let g = pl.game(cx, cz, metres: 0)
            let d = hypot(g.x - c.x, g.z - c.z)
            if d < 900 { picked.append((d, b)) }
        }
        picked.sort { $0.d < $1.d }
        for (k, (_, b)) in picked.prefix(700).enumerated() {
            let pts = b.ring
            let cx = pts.reduce(0) { $0 + $1.x } / Double(pts.count), cz = pts.reduce(0) { $0 + $1.z } / Double(pts.count)
            let ground = pts.map { v.near.height($0.x, $0.z) }.min() ?? v.near.height(cx, cz)
            let base = ground - 0.5, top = ground + b.metres
            // Outline turning anticlockwise seen from above (x east, z north), so the walls face out.
            let a2 = zip(pts, pts.dropFirst() + [pts[0]]).reduce(0) { $0 + $1.0.x * $1.1.z - $1.1.x * $1.0.z }
            let ring = a2 < 0 ? Array(pts.reversed()) : pts
            func P(_ p: (x: Double, z: Double), _ y: Double) -> SIMD3<Float> { pull(pl.game(p.x, p.z, metres: y), centre: c) }
            for i in 0..<ring.count {
                let p = ring[i], q = ring[(i + 1) % ring.count]
                let v0 = P(p, base), v1 = P(q, base), v2 = P(q, top), v3 = P(p, top)
                var nrm = simd_cross(v1 - v0, v3 - v0)
                let l = simd_length(nrm)
                if l < 1e-6 { continue }
                nrm /= l
                let s = UInt32(m.positions.count)
                m.positions += [v0, v1, v2, v3]
                m.normals += [nrm, nrm, nrm, nrm]
                // Facing out whichever way the hole's frame turned the outline.
                if simd_dot(nrm, (v0 + v1) / 2 - P((cx, cz), base)) >= 0 {
                    m.indices += [s, s + 1, s + 2, s, s + 2, s + 3]
                } else {
                    m.normals.replaceSubrange(m.normals.count - 4..<m.normals.count, with: repeatElement(-nrm, count: 4))
                    m.indices += [s, s + 2, s + 1, s, s + 3, s + 2]
                }
                m.faceMaterials += [0, 0]
            }
            // Flat roof: a fan from the middle (fine for the near-convex outlines most buildings have).
            let mid = P((cx, cz), top), s = UInt32(m.positions.count)
            m.positions.append(mid); m.normals.append([0, 1, 0])
            for p in ring { m.positions.append(P(p, top)); m.normals.append([0, 1, 0]) }
            let roof: UInt32 = k % 3 == 0 ? 2 : 1
            for i in 0..<ring.count {
                let a = s + 1 + UInt32(i), b = s + 1 + UInt32((i + 1) % ring.count)
                let n1 = simd_cross(m.positions[Int(a)] - mid, m.positions[Int(b)] - mid)
                m.indices += n1.y >= 0 ? [s, a, b] : [s, b, a]
                m.faceMaterials.append(roof)
            }
        }
        return m.indices.isEmpty ? nil : m
    }

    /// Entities for the surroundings worked out by `vistaPrep`.
    static func vistaEntities(_ p: VistaPrep) -> [Entity] {
        var out: [Entity] = []
        for vm in [p.near, p.far].compactMap({ $0 }) {
            guard let tex = try? TextureResource(image: vm.image, options: .init(semantic: .color, mipmapsMode: .allocateAndGenerateAll)) else { continue }
            var desc = MeshDescriptor(name: "vista")
            desc.positions = MeshBuffers.Positions(vm.positions)
            desc.normals = MeshBuffers.Normals(vm.normals)
            desc.textureCoordinates = MeshBuffers.TextureCoordinates(vm.uvs)
            desc.primitives = .triangles(vm.indices)
            guard let mesh = try? MeshResource.generate(from: [desc]) else { continue }
            var mat = SimpleMaterial(color: .white, roughness: 1, isMetallic: false)
            mat.color = .init(tint: .white, texture: .init(tex))
            let e = ModelEntity(mesh: mesh, materials: [mat])
            e.name = "vista"
            out.append(e)
        }
        if let h = p.houses {
            var desc = MeshDescriptor(name: "houses")
            desc.positions = MeshBuffers.Positions(h.positions)
            desc.normals = MeshBuffers.Normals(h.normals)
            desc.primitives = .triangles(h.indices)
            desc.materials = .perFace(h.faceMaterials)
            if let mesh = try? MeshResource.generate(from: [desc]) {
                let e = ModelEntity(mesh: mesh, materials: [matte("#efe5d3"), matte("#8f6f62"), matte("#7c838c")])
                e.name = "houses"
                out.append(e)
            }
        }
        return out
    }

    /// For the hole's own ground picture: the near photo drawn in the hole's frame (CGContext already set up
    /// with game x, z as its coordinates), so the picture's edges can fade into the real ground beyond.
    nonisolated static func drawNearPhoto(_ H: Hole, in ctx: CGContext) -> Bool {
        guard let key = H.realCourseID, let pl = H.placement, let v = Vista.forCourse(key) else { return false }
        let s = RealPlacement.scale
        // Course yards to game: rotate by the hole's direction and scale, tee to the origin.
        let t = CGAffineTransform(a: s * pl.uz, b: s * pl.ux, c: -s * pl.ux, d: s * pl.uz,
                                  tx: -s * (pl.teeX * pl.uz - pl.teeZ * pl.ux), ty: -s * (pl.teeX * pl.ux + pl.teeZ * pl.uz))
        ctx.saveGState()
        ctx.concatenate(t)
        ctx.interpolationQuality = .high
        // CoreGraphics draws an image's first row at the rect's top (largest z = north), as the photo has it.
        ctx.draw(v.near.photo, in: CGRect(x: v.near.x0, y: v.near.z0, width: v.near.x1 - v.near.x0, height: v.near.z1 - v.near.z0))
        ctx.restoreGState()
        return true
    }
}
