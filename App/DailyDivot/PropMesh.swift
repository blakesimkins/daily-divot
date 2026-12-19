import Foundation
import simd

/// Builds a whole prop (a tree, the far hills) as one mesh, so it draws in one or two calls instead of one per
/// piece. RealityKit draws each model's material once per entity, and a real course has a couple of hundred
/// trees: built from separate spheres, cylinders and outline shells, each tree was nine draw calls.
///
/// Every piece's colour comes from a small swatch texture (see `PropPalette`), so all the painted pieces share
/// one material. Outlines (an inside-out copy drawn in ink, like `WorldBuilder.hull`) and unlit white (snow,
/// clouds) are the only other materials. Shapes match RealityKit's generated ones: centred on their own
/// origin, cylinders and cones along y.
struct PropMesh {
    /// Which material a face uses: painted (matte, coloured by the swatch texture), unlit white, or ink outline.
    enum Slot: UInt32 { case paint = 0, white = 1, ink = 2 }

    enum Shape {
        case sphere(r: Double, slices: Int = 20, stacks: Int = 14)
        case cylinder(r: Double, h: Double, slices: Int = 20)
        case cone(r: Double, h: Double, slices: Int = 20)
        case box(w: Double, h: Double, d: Double)
    }

    private(set) var positions: [SIMD3<Float>] = []
    private(set) var normals: [SIMD3<Float>] = []
    private(set) var uvs: [SIMD2<Float>] = []
    private(set) var indices: [UInt32] = []
    /// One slot per triangle.
    private(set) var faceSlots: [UInt32] = []
    var isEmpty: Bool { positions.isEmpty }
    /// The slots in use, in order, so the model only gets the materials it needs.
    var slotsUsed: [Slot] { Slot.allCases.filter { s in faceSlots.contains(s.rawValue) } }

    /// Adds a shape, turned by `yaw` (about y) after `roll` (about z), then moved to `at`. `uv` picks its colour in the
    /// swatch texture. `outline` also adds an ink shell that much bigger (a scale, as `WorldBuilder.hull` takes).
    mutating func add(_ shape: Shape, at p: SIMD3<Double>, yaw: Double = 0, roll: Double = 0,
                      slot: Slot = .paint, uv: SIMD2<Float> = .zero, outline: Double? = nil) {
        append(shape, at: p, yaw: yaw, roll: roll, scale: 1, slot: slot, uv: uv)
        if let outline { append(shape, at: p, yaw: yaw, roll: roll, scale: outline, slot: .ink, uv: uv) }
    }

    /// A shape's triangles in its own space: positions, normals, and triangles wound so that
    /// cross(b - a, c - a) points out of the shape (RealityKit's front face).
    static func geometry(_ shape: Shape) -> (p: [SIMD3<Double>], n: [SIMD3<Double>], tris: [UInt32]) {
        var p: [SIMD3<Double>] = [], n: [SIMD3<Double>] = [], t: [UInt32] = []
        func quad(_ a: UInt32, _ b: UInt32, _ c: UInt32, _ d: UInt32) { t += [a, b, c, a, c, d] }
        switch shape {
        case let .sphere(r, slices, stacks):
            for j in 0...stacks {
                let phi = Double.pi * Double(j) / Double(stacks)   // 0 at the top
                for i in 0...slices {
                    let th = 2 * Double.pi * Double(i) / Double(slices)
                    let v = SIMD3(sin(phi) * sin(th), cos(phi), sin(phi) * cos(th))
                    p.append(v * r); n.append(v)
                }
            }
            let row = UInt32(slices + 1)
            for j in 0..<UInt32(stacks) {
                for i in 0..<UInt32(slices) {
                    let a = j * row + i, b = a + row
                    quad(a, b, b + 1, a + 1)
                }
            }
        case let .cylinder(r, h, slices):
            ring(&p, &n, &t, r0: r, r1: r, y0: -h / 2, y1: h / 2, slices: slices)
            cap(&p, &n, &t, r: r, y: h / 2, up: true, slices: slices)
            cap(&p, &n, &t, r: r, y: -h / 2, up: false, slices: slices)
        case let .cone(r, h, slices):
            ring(&p, &n, &t, r0: r, r1: 0, y0: -h / 2, y1: h / 2, slices: slices)
            cap(&p, &n, &t, r: r, y: -h / 2, up: false, slices: slices)
        case let .box(w, h, d):
            let e = SIMD3(w / 2, h / 2, d / 2)
            for axis in 0..<3 {
                for sign in [-1.0, 1.0] {
                    var nn = SIMD3<Double>.zero; nn[axis] = sign
                    // Two directions across the face, ordered so that u × v points along the normal.
                    var u = SIMD3<Double>.zero, v = SIMD3<Double>.zero
                    u[(axis + 1) % 3] = 1; v[(axis + 2) % 3] = 1
                    if sign < 0 { swap(&u, &v) }
                    let c = nn * e
                    let b = UInt32(p.count)
                    for (su, sv) in [(-1.0, -1.0), (1.0, -1.0), (1.0, 1.0), (-1.0, 1.0)] {
                        p.append(c + u * e * su + v * e * sv); n.append(nn)
                    }
                    quad(b, b + 1, b + 2, b + 3)
                }
            }
        }
        return (p, n, t)
    }

    /// The side of a cylinder or cone: smooth normals, slanted for a cone.
    private static func ring(_ p: inout [SIMD3<Double>], _ n: inout [SIMD3<Double>], _ t: inout [UInt32],
                             r0: Double, r1: Double, y0: Double, y1: Double, slices: Int) {
        let b = UInt32(p.count), slope = (r0 - r1) / (y1 - y0)
        for i in 0...slices {
            let th = 2 * Double.pi * Double(i) / Double(slices), s = sin(th), c = cos(th)
            let nn = simd_normalize(SIMD3(s, slope, c))
            p.append(SIMD3(s * r0, y0, c * r0)); n.append(nn)
            p.append(SIMD3(s * r1, y1, c * r1)); n.append(nn)
        }
        for i in 0..<UInt32(slices) {
            let a = b + i * 2   // bottom, top, next bottom, next top
            t += [a, a + 2, a + 1, a + 1, a + 2, a + 3]
        }
    }

    /// A flat disc closing a cylinder or cone.
    private static func cap(_ p: inout [SIMD3<Double>], _ n: inout [SIMD3<Double>], _ t: inout [UInt32],
                            r: Double, y: Double, up: Bool, slices: Int) {
        let nn = SIMD3<Double>(0, up ? 1 : -1, 0), centre = UInt32(p.count)
        p.append(SIMD3(0, y, 0)); n.append(nn)
        for i in 0...slices {
            let th = 2 * Double.pi * Double(i) / Double(slices)
            p.append(SIMD3(sin(th) * r, y, cos(th) * r)); n.append(nn)
        }
        for i in 0..<UInt32(slices) {
            let a = centre + 1 + i
            t += up ? [centre, a, a + 1] : [centre, a + 1, a]
        }
    }

    private mutating func append(_ shape: Shape, at at: SIMD3<Double>, yaw: Double, roll: Double, scale: Double,
                                 slot: Slot, uv: SIMD2<Float>) {
        let g = Self.geometry(shape)
        let cy = cos(yaw), sy = sin(yaw), cr = cos(roll), sr = sin(roll)
        // Roll about z, then yaw about y (right-handed, as simd_quatf(angle:axis:) turns).
        func turn(_ v: SIMD3<Double>) -> SIMD3<Double> {
            let x1 = v.x * cr - v.y * sr, y1 = v.x * sr + v.y * cr, z1 = v.z
            return SIMD3(x1 * cy + z1 * sy, y1, -x1 * sy + z1 * cy)
        }
        let base = UInt32(positions.count)
        for k in g.p.indices {
            let q = turn(g.p[k] * scale) + at
            positions.append(SIMD3(Float(q.x), Float(q.y), Float(q.z)))
            let nn = turn(g.n[k])
            normals.append(SIMD3(Float(nn.x), Float(nn.y), Float(nn.z)))
            uvs.append(uv)
        }
        indices += g.tris.map { $0 + base }
        faceSlots += Array(repeating: slot.rawValue, count: g.tris.count / 3)
    }
}

extension PropMesh.Slot: CaseIterable {}

/// The colours a set of props are painted in, as swatches in one small texture: each colour gets a 4-texel
/// square, and a piece's texture coordinate sits in the middle of its square, so it reads back exactly that colour.
/// The texture is always `capacity` squares wide, so a coordinate handed out never moves.
struct PropPalette {
    static let capacity = 32
    static let cell = 4
    static let width = capacity * cell
    private(set) var hexes: [String] = []

    /// The texture coordinate for a colour, adding it to the palette if it's new. Past `capacity` colours a
    /// new one shares the last square (no prop set comes near that).
    mutating func uv(_ hex: String) -> SIMD2<Float> {
        let h = hex.lowercased()
        var k = hexes.firstIndex(of: h) ?? hexes.count
        if k == hexes.count {
            if hexes.count < Self.capacity { hexes.append(h) } else { k = Self.capacity - 1 }
        }
        return SIMD2((Float(k) + 0.5) / Float(Self.capacity), 0.5)
    }
}
