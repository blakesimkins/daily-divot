import Foundation
import CoreGraphics
import simd
import DivotCore

/// The slow part of building a hole's world, worked out off the main thread.
///
/// Building a world used to take a noticeable moment on the main thread, inside RealityKit's frame
/// update: about 70,000 height and surface lookups for the ground, a few thousand more for the pond
/// edges, outlines and putting grid, and on real courses a picture of the mapped ground up to 3072 by
/// 4096 pixels. All of that is plain data, so `prepare` does it on any thread. `WorldBuilder.build`
/// then only turns the data into meshes and entities, which RealityKit wants on the main thread.
///
/// `prepare` reads only a hole's layout (ground, hazards, shapes). That is fixed once `Course.hole`
/// returns it. It never reads the wind or the conditions, which `Hole.apply` changes on the main
/// thread when a hole starts.
extension WorldBuilder {
    struct Prep: @unchecked Sendable {   // @unchecked: CGImage is immutable, and Hole's layout is never changed after it's made
        let hole: Hole
        let ground: Ground?
        let waters: [Water]
        /// Every ink outline, joined into one mesh (all of them share one material).
        let ink: InkMesh
        let green: GreenGrid.Lines
        /// Real courses: the real land, sea and buildings round the hole (see Vista.swift).
        var vista: VistaPrep? = nil
    }

    enum Ground {
        /// Generated holes: the grid with one colour per square.
        case tiles(positions: [SIMD3<Float>], normals: [SIMD3<Float>], indices: [UInt32], faceMaterials: [UInt32], colors: [TileColor])
        /// Real courses: the grid with a picture of the mapped ground laid over it.
        case picture(positions: [SIMD3<Float>], normals: [SIMD3<Float>], uvs: [SIMD2<Float>], indices: [UInt32], image: CGImage)
    }

    /// One ground colour: a hex colour, lightened for the mown stripes on a fairway.
    struct TileColor: Hashable {
        let hex: String
        let stripe: Bool
    }

    struct InkMesh {
        var positions: [SIMD3<Float>] = []
        var indices: [UInt32] = []
    }

    nonisolated static func prepare(_ H: Hole) -> Prep {
        let ws = waters(H)
        return Prep(hole: H, ground: H.theme.kind == .terrain ? ground(H) : nil, waters: ws,
                    ink: inkMesh(H, ws: ws), green: GreenGrid.lines(H), vista: vistaPrep(H))
    }

    // MARK: ground

    /// Smooth normals from neighbouring heights on the ground grid.
    nonisolated static func smoothNormals(_ pos: [SIMD3<Float>], nu: Int, nv: Int) -> [SIMD3<Float>] {
        let stride = nu + 1
        var nrm = [SIMD3<Float>](repeating: [0, 1, 0], count: pos.count)
        for j in 0...nv {
            for i in 0...nu {
                let l = pos[j * stride + max(0, i - 1)], r = pos[j * stride + min(nu, i + 1)]
                let d = pos[max(0, j - 1) * stride + i], u = pos[min(nv, j + 1) * stride + i]
                var n = simd_cross(u - d, r - l)
                if n.y < 0 { n = -n }
                let len = simd_length(n)
                nrm[j * stride + i] = len > 0 ? n / len : [0, 1, 0]
            }
        }
        return nrm
    }

    /// The ground, as a grid aligned with the hole (same grid as the web game), smooth-shaded
    /// like soft clay. Each square is coloured by its surface; real courses get a picture instead.
    nonisolated static func ground(_ H: Hole) -> Ground? {
        let levels = pondLevels(H)
        let th = H.theme
        let grid = Grid(H)
        let D = grid.D, Rt = grid.Rt
        let U = grid.U, v0 = grid.v0, v1 = grid.v1, nu = grid.nu, nv = grid.nv
        let stride = nu + 1

        var pos = [SIMD3<Float>](repeating: .zero, count: stride * (nv + 1))
        for j in 0...nv {
            for i in 0...nu {
                let u = -U + 2 * U * Double(i) / Double(nu), v = v0 + (v1 - v0) * Double(j) / Double(nv)
                let x = D.x * v + Rt.x * u, z = D.z * v + Rt.z * u
                pos[j * stride + i] = SIMD3(Float(x), Float(H.height(x, z)), Float(z))
            }
        }
        let nrm = smoothNormals(pos, nu: nu, nv: nv)

        // Real courses: one picture of the mapped ground, drawn with smooth edges, laid over the grid.
        if !H.shapes.isEmpty {
            guard let image = groundPicture(H, grid: grid) else { return nil }
            var uv = [SIMD2<Float>](repeating: .zero, count: pos.count)
            for j in 0...nv {
                for i in 0...nu { uv[j * stride + i] = SIMD2(Float(i) / Float(nu), Float(j) / Float(nv)) }
            }
            var idx: [UInt32] = []
            idx.reserveCapacity(nu * nv * 6)
            for j in 0..<nv {
                for i in 0..<nu {
                    let a = UInt32(j * stride + i), b = a + 1, c = a + UInt32(stride), d = c + 1
                    let pa = pos[Int(a)], pb = pos[Int(b)], pc = pos[Int(c)], pd = pos[Int(d)]
                    let cx = Double(pa.x + pb.x + pc.x + pd.x) / 4, cz = Double(pa.z + pb.z + pc.z + pd.z) / 4
                    if hypot(cx - H.cup.x, cz - H.cup.z) < cupGap { continue }
                    let n1 = simd_cross(pb - pa, pc - pa)
                    if n1.y >= 0 { idx += [a, b, c, b, d, c] } else { idx += [a, c, b, b, c, d] }
                }
            }
            return .picture(positions: pos, normals: nrm, uvs: uv, indices: idx, image: image)
        }

        var idx: [UInt32] = []
        var faceMat: [UInt32] = []
        var colors: [TileColor] = []
        var colorIndex: [TileColor: UInt32] = [:]
        func material(_ c: TileColor) -> UInt32 {
            if let m = colorIndex[c] { return m }
            let m = UInt32(colors.count)
            colors.append(c); colorIndex[c] = m
            return m
        }
        idx.reserveCapacity(nu * nv * 6)
        faceMat.reserveCapacity(nu * nv * 2)
        for j in 0..<nv {
            for i in 0..<nu {
                let a = UInt32(j * stride + i), b = a + 1, c = a + UInt32(stride), d = c + 1
                let pa = pos[Int(a)], pb = pos[Int(b)], pc = pos[Int(c)], pd = pos[Int(d)]
                let cx = Double(pa.x + pb.x + pc.x + pd.x) / 4, cz = Double(pa.z + pb.z + pc.z + pd.z) / 4
                // Leave a gap round the cup; cupApron() fills it with a finer, round-edged patch that has a real hole in it.
                if hypot(cx - H.cup.x, cz - H.cup.z) < cupGap { continue }
                let h = Double(pa.y + pb.y + pc.y + pd.y) / 4
                let v = v0 + (v1 - v0) * (Double(j) + 0.5) / Double(nv)
                let s = H.surface(cx, cz)
                var key = SurfaceColor.of(s, in: th)
                // First cut of rough next to the fairway, and a fringe round the green.
                // (Grass worlds only: on ice, ash or moon dust a green band looks wrong.)
                // Real courses draw their own mapped edges, so no made-up first cut or round fringe.
                let grassy = th.rough == .rough && H.shapes.isEmpty
                if grassy && s == th.rough && H.closestPath(cx, cz).distance < H.fairwayHalfWidth + 5 { key = SurfaceColor.firstCut }
                if grassy && s != th.green && hypot(cx - H.cup.x, cz - H.cup.z) < H.greenRadius + 3 && s != (th.bunker ?? th.green) { key = SurfaceColor.fringe }
                if h < H.lostBelow + 5 { key = "#1b1530" }
                else if let sea = th.sea, h < sea - 0.2 { key = "#e8c98a" }
                for bd in H.bands where bd.kind != .void && abs((cx - bd.x) * bd.tx + (cz - bd.z) * bd.tz) < bd.halfWidth && h < bd.base - 1 {
                    key = bd.kind == .lava ? "#3a1a1a" : "#2d6f9a"
                }
                // Only squares wholly under water: a half-dry one would show as a dark tooth on the bank.
                let top = Double(max(pa.y, pb.y, pc.y, pd.y))
                for (i, p) in H.ponds.enumerated() where hypot(cx - p.x, cz - p.z) < p.r + 2 && top < levels[i] { key = "#2d6f9a" }
                // Mown stripes on the fairway.
                let stripe = s == th.fair && Int((v / 11).rounded(.down)) % 2 != 0
                let m = material(TileColor(hex: key, stripe: stripe))
                // Wind each triangle so it faces up.
                let n1 = simd_cross(pb - pa, pc - pa)
                if n1.y >= 0 { idx += [a, b, c, b, d, c] } else { idx += [a, c, b, b, c, d] }
                faceMat += [m, m]
            }
        }
        return .tiles(positions: pos, normals: nrm, indices: idx, faceMaterials: faceMat, colors: colors)
    }

    // MARK: cartoon outlines

    /// Adds a thin ink ribbon laid on the ground along a line of (x, z) points: the drawn outline
    /// round the fairway, green, ponds and bunkers. `flat` draws it level at that height (a waterline).
    nonisolated static func inkStrip(_ H: Hole, _ pts: [(x: Double, z: Double)], width: Double = 0.55, closed: Bool,
                                     flat: Double? = nil, into m: inout InkMesh) {
        guard pts.count > 1 else { return }
        var ps = pts
        if closed { ps.append(pts[0]) }
        let base = UInt32(m.positions.count)
        for (k, p) in ps.enumerated() {
            let q = ps[min(k + 1, ps.count - 1)], o = ps[max(k - 1, 0)]
            var tx = q.x - o.x, tz = q.z - o.z
            let l = max(1e-6, hypot(tx, tz)); tx /= l; tz /= l
            let nx = -tz * width / 2, nz = tx * width / 2
            for (x, z) in [(p.x + nx, p.z + nz), (p.x - nx, p.z - nz)] {
                m.positions.append(SIMD3(Float(x), Float(flat ?? (H.height(x, z) + 0.12)), Float(z)))
            }
            if k > 0 {
                let b = base + UInt32(k * 2)
                m.indices += [b - 2, b - 1, b, b - 1, b + 1, b,  b - 2, b, b - 1, b - 1, b, b + 1]   // both sides
            }
        }
    }

    /// The ink outlines round the fairway, green, ponds and bunkers, as one mesh.
    nonisolated static func inkMesh(_ H: Hole, ws: [Water]) -> InkMesh {
        var mesh = InkMesh()
        guard H.theme.kind == .terrain else { return mesh }
        let fw = H.fairwayHalfWidth
        /// Splits a line into the runs where `keep` holds, so a line never crosses into a bunker,
        /// pond or the inside of a bend.
        func runs(_ pts: [(x: Double, z: Double)], closed: Bool, _ keep: (Double, Double) -> Bool) -> [([(x: Double, z: Double)], Bool)] {
            let ok = pts.map { keep($0.x, $0.z) }
            if ok.allSatisfy({ $0 }) { return [(pts, closed)] }
            var out: [([(x: Double, z: Double)], Bool)] = [], cur: [(x: Double, z: Double)] = []
            // For a closed ring, start right after a gap so the run that wraps round stays whole.
            let start = closed ? (ok.firstIndex(of: false) ?? 0) : 0
            for k in 0..<(pts.count + (closed ? 1 : 0)) {
                let i = (start + k) % pts.count
                if ok[i] { cur.append(pts[i]) } else { if cur.count > 1 { out.append((cur, false)) }; cur = [] }
            }
            if cur.count > 1 { out.append((cur, false)) }
            return out
        }
        func inBunkerOrPond(_ x: Double, _ z: Double, pad: Double) -> Bool {
            H.bunkers.contains { hypot(x - $0.x, z - $0.z) < $0.r + pad } || H.ponds.contains { hypot(x - $0.x, z - $0.z) < $0.r + 2 + pad }
                || ws.contains { $0.contains(x, z, inset: -pad) }
        }
        func add(_ pts: [(x: Double, z: Double)], closed: Bool, width: Double = 0.55, _ keep: (Double, Double) -> Bool) {
            for (r, c) in runs(pts, closed: closed, keep) { inkStrip(H, r, width: width, closed: c, into: &mesh) }
        }
        /// Pond outlines are drawn on the water, right against the bank, so a steep bank can't hide
        /// parts of them. They stop where two ponds run into each other.
        func waterlines() {
            for (i, w) in ws.enumerated() {
                for (r, c) in runs(w.edge(-0.05), closed: true, { x, z in
                    !ws.indices.contains { $0 != i && ws[$0].level == w.level && ws[$0].contains(x, z, inset: 0.2) }
                }) {
                    inkStrip(H, r, width: 0.8, closed: c, flat: w.level + 0.06, into: &mesh)
                }
            }
        }
        // Real courses: ink round the mapped fairways, greens, tees and bunkers instead of the made-up ones.
        if !H.shapes.isEmpty {
            for sh in H.shapes where [.fairway, .green, .tee, .bunker].contains(sh.kind) {
                let w = sh.kind == .bunker ? 0.3 : 0.35
                for ring in sh.rings {
                    add(ring, closed: true, width: w) { x, z in
                        !H.ponds.contains { hypot(x - $0.x, z - $0.z) < $0.r + 2 } && !ws.contains { $0.contains(x, z, inset: -0.6) }
                    }
                }
            }
            waterlines()
            return mesh
        }
        // Fairway edges, stopping short of the green. Where the path bends, the inside edge would
        // fold over itself (the crossed lines), so points that end up inside the fairway are dropped.
        let end = H.length - H.greenRadius - 2
        let green = H.greenRadius + 3
        for side in [-1.0, 1.0] {
            var line: [(x: Double, z: Double)] = []
            var t = -8.0
            while t <= end {
                let p = H.point(at: max(0, t)), off = side * fw
                // Before the tee (t < 0) extend straight back along the first segment.
                let back = min(0, t)
                line.append((p.x - p.tz * off + p.tx * back, p.z + p.tx * off + p.tz * back))
                t += 1
            }
            add(line, closed: false) { x, z in
                (hypot(x, z) < 12 || H.closestPath(x, z).distance > fw - 0.6)
                    && hypot(x - H.cup.x, z - H.cup.z) > green + 0.5
                    && !inBunkerOrPond(x, z, pad: 0.6)
            }
        }
        func ring(_ x: Double, _ z: Double, _ r: Double, _ n: Int = 48) -> [(x: Double, z: Double)] {
            (0..<n).map { let a = Double($0) / Double(n) * 2 * .pi; return (x + sin(a) * r, z + cos(a) * r) }
        }
        add(ring(H.cup.x, H.cup.z, green, 72), closed: true) { x, z in !inBunkerOrPond(x, z, pad: 0.6) }
        waterlines()
        for b in H.bunkers {
            add(ring(b.x, b.z, b.r, 28), closed: true, width: 0.45) { x, z in
                !H.ponds.contains { hypot(x - $0.x, z - $0.z) < $0.r + 2 }
                    && !H.bunkers.contains { $0.x != b.x && $0.z != b.z && hypot(x - $0.x, z - $0.z) < $0.r - 0.2 }
            }
        }
        return mesh
    }
}
