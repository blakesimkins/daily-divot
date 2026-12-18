import RealityKit
import UIKit

/// The golf ball's look, made in code: a sphere mesh whose texture is laid out by angle, dimples,
/// the design's pattern and anything the player drew. The ball maker and the game use the same
/// mesh and texture, so a drawing sits in the same place on both.
///
/// Texture layout: texel (i, j) is the direction at longitude θ = (i + 0.5) / w · 2π and
/// colatitude φ = (j + 0.5) / h · π, that is (sin φ cos θ, cos φ, sin φ sin θ). Row 0 is the top (+y).
@MainActor
enum BallTexture {
    nonisolated static let w = 512, h = 256

    /// If drawings show up on the opposite half of the ball (top for bottom), flip this.
    nonisolated static let flipV = true

    /// Unit direction for a texture position (in texels, fractions allowed).
    nonisolated static func direction(_ fi: Float, _ fj: Float) -> SIMD3<Float> {
        let th = fi / Float(w) * 2 * .pi, ph = fj / Float(h) * .pi
        return [sin(ph) * cos(th), cos(ph), sin(ph) * sin(th)]
    }

    /// Texture position (in texels, fractions) of a unit direction.
    nonisolated static func texel(_ d: SIMD3<Float>) -> (Float, Float) {
        var th = atan2(d.z, d.x)
        if th < 0 { th += 2 * .pi }
        let ph = acos(max(-1, min(1, d.y)))
        return (th / (2 * .pi) * Float(w), ph / .pi * Float(h))
    }

    // MARK: mesh

    /// A ball mesh with texture coordinates matching the layout above.
    static func mesh(radius: Float) -> MeshResource {
        let seg = 64, rings = 32
        var pos: [SIMD3<Float>] = [], nor: [SIMD3<Float>] = [], uv: [SIMD2<Float>] = []
        for r in 0...rings {
            for s in 0...seg {
                let u = Float(s) / Float(seg), v = Float(r) / Float(rings)
                let d = direction(u * Float(w), v * Float(h))
                pos.append(d * radius); nor.append(d)
                uv.append([u, flipV ? 1 - v : v])
            }
        }
        var idx: [UInt32] = []
        func tri(_ a: Int, _ b: Int, _ c: Int) {
            // Keep every triangle facing outward, whatever way the angles run.
            let n = simd_cross(pos[b] - pos[a], pos[c] - pos[a])
            let mid = pos[a] + pos[b] + pos[c]
            if simd_dot(n, mid) >= 0 { idx += [UInt32(a), UInt32(b), UInt32(c)] } else { idx += [UInt32(a), UInt32(c), UInt32(b)] }
        }
        for r in 0..<rings {
            for s in 0..<seg {
                let a = r * (seg + 1) + s, b = a + 1, c = a + seg + 1, d = c + 1
                if r != 0 { tri(a, c, b) }
                if r != rings - 1 { tri(b, c, d) }
            }
        }
        var desc = MeshDescriptor(name: "ball")
        desc.positions = MeshBuffer(pos)
        desc.normals = MeshBuffer(nor)
        desc.textureCoordinates = MeshBuffer(uv)
        desc.primitives = .triangles(idx)
        return (try? MeshResource.generate(from: [desc])) ?? .generateSphere(radius: radius)
    }

    // MARK: dimples

    /// Depth of the dimple under each texel, 0 (none) to 1 (centre of a dimple).
    private static let depth: [Float] = {
        // ~330 dimples spread evenly over the ball (a Fibonacci sphere).
        let n = 330
        var pts: [SIMD3<Float>] = []
        let golden = Float.pi * (3 - Float(5.0.squareRoot()))
        for i in 0..<n {
            let y = 1 - 2 * (Float(i) + 0.5) / Float(n), r = (1 - y * y).squareRoot(), a = golden * Float(i)
            pts.append([r * cos(a), y, r * sin(a)])
        }
        pts.sort { $0.y < $1.y }
        let ys = pts.map(\.y)
        let rad: Float = 0.088, cosRad = cos(rad), band = sin(rad) + 0.01
        var out = [Float](repeating: 0, count: w * h)
        for j in 0..<h {
            for i in 0..<w {
                let d = direction(Float(i) + 0.5, Float(j) + 0.5)
                // Only dimples at about the same height can touch this texel.
                var best: Float = -1
                var lo = 0, hi = ys.count
                while lo < hi { let m = (lo + hi) / 2; if ys[m] < d.y - band { lo = m + 1 } else { hi = m } }
                var k = lo
                while k < ys.count && ys[k] <= d.y + band {
                    let c = simd_dot(d, pts[k])
                    if c > best { best = c }
                    k += 1
                }
                if best > cosRad {
                    let a = acos(min(1, best)) / rad
                    out[j * w + i] = 1 - a * a
                }
            }
        }
        return out
    }()

    /// Brightness of each texel: a little darker in each dimple, darkest at its rim side.
    static let shade: [Float] = {
        var out = [Float](repeating: 1, count: w * h)
        for j in 0..<h {
            for i in 0..<w {
                let k = j * w + i
                // Darker in the dimple, plus a lit and a shadowed edge so dimples read without a normal map.
                let up = depth[max(0, j - 1) * w + i], dn = depth[min(h - 1, j + 1) * w + i]
                out[k] = 1 - 0.2 * depth[k] + 0.12 * (dn - up)
            }
        }
        return out
    }()

    // MARK: colour layers

    private static var baseCache: (BallDesign, [UInt8])?

    /// The design's colours and pattern, before dimples and drawing (RGB, 3 bytes a texel).
    static func base(_ design: BallDesign) -> [UInt8] {
        var key = design; key.paint = nil
        if let c = baseCache, c.0 == key { return c.1 }
        let body = rgb(design.body), accent = rgb(design.accent)
        var out = [UInt8](repeating: 0, count: w * h * 3)
        for j in 0..<h {
            for i in 0..<w {
                var k: Float = 0
                if design.pattern != .plain {
                    // 3 x 3 samples per texel, so pattern edges come out smooth rather than stepped.
                    for sj in 0..<3 {
                        for si in 0..<3 {
                            let d = direction(Float(i) + (Float(si) + 0.5) / 3, Float(j) + (Float(sj) + 0.5) / 3)
                            if design.isAccent(d.x, d.y, d.z) { k += 1 }
                        }
                    }
                    k /= 9
                }
                let c = body + (accent - body) * k, o = (j * w + i) * 3
                out[o] = UInt8(min(255, c.x * 255)); out[o + 1] = UInt8(min(255, c.y * 255)); out[o + 2] = UInt8(min(255, c.z * 255))
            }
        }
        baseCache = (key, out)
        return out
    }

    /// Base colours, with the drawing on top and the dimples over both, as an image for a texture.
    static func compose(base: [UInt8], paint: [UInt8]?) -> CGImage? {
        var bytes = [UInt8](repeating: 255, count: w * h * 4)
        compose(base: base, paint: paint, into: &bytes, rows: 0..<h)
        return cgImage(bytes, alpha: false)
    }

    /// Recolour only some rows of an RGBA buffer (fast enough to run while drawing).
    static func compose(base: [UInt8], paint: [UInt8]?, into bytes: inout [UInt8], rows: Range<Int>) {
        let n0 = rows.lowerBound * w, n1 = rows.upperBound * w
        shade.withUnsafeBufferPointer { sh in
        base.withUnsafeBufferPointer { bs in
        bytes.withUnsafeMutableBufferPointer { out in
            func put(_ pa: UnsafeBufferPointer<UInt8>?) {
                for k in n0..<n1 {
                    var r = Float(bs[k * 3]), g = Float(bs[k * 3 + 1]), b = Float(bs[k * 3 + 2])
                    if let pa {
                        let a = Float(pa[k * 4 + 3]) * (1 / 255)
                        if a > 0 {
                            r += (Float(pa[k * 4]) - r) * a
                            g += (Float(pa[k * 4 + 1]) - g) * a
                            b += (Float(pa[k * 4 + 2]) - b) * a
                        }
                    }
                    let s = sh[k], o = k * 4
                    out[o] = UInt8(max(0, min(255, r * s))); out[o + 1] = UInt8(max(0, min(255, g * s))); out[o + 2] = UInt8(max(0, min(255, b * s)))
                }
            }
            if let paint { paint.withUnsafeBufferPointer { put($0) } } else { put(nil) }
        }}}
    }

    // MARK: materials

    private static var cache: (BallDesign, TextureResource)?

    /// A dimpled ball material with the design's colours, pattern and drawing.
    static func material(_ design: BallDesign) -> RealityKit.Material {
        var tex: TextureResource?
        if let c = cache, c.0 == design { tex = c.1 } else {
            let img = compose(base: base(design), paint: BallPaint.decode(design.paint))
            tex = img.flatMap { try? TextureResource(image: $0, options: .init(semantic: .color)) }
            if let tex { cache = (design, tex) }
        }
        return material(texture: tex, fallback: design.body)
    }

    static func material(texture: TextureResource?, fallback: String = "#ffffff") -> RealityKit.Material {
        var m = PhysicallyBasedMaterial()
        if let texture { m.baseColor = .init(tint: .white, texture: .init(texture)) } else { m.baseColor = .init(tint: UIColor(hex: fallback)) }
        m.roughness = 0.55
        m.metallic = 0.0
        return m
    }

    // MARK: helpers

    nonisolated static func rgb(_ hex: String) -> SIMD3<Float> {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(hex: hex).getRed(&r, green: &g, blue: &b, alpha: &a)
        return [Float(r), Float(g), Float(b)]
    }

    nonisolated static func cgImage(_ bytes: [UInt8], alpha: Bool) -> CGImage? {
        guard let provider = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        let info: CGImageAlphaInfo = alpha ? .premultipliedLast : .noneSkipLast
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
                       space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: info.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}

/// The player's drawing on the ball: RGBA, one texel per texture texel, stored as a PNG.
enum BallPaint {
    nonisolated(unsafe) private static var decoded: (Data, [UInt8])?

    /// Pixels of a stored drawing (straight, not premultiplied, alpha), or nil if there is none.
    static func decode(_ data: Data?) -> [UInt8]? {
        guard let data else { return nil }
        if let d = decoded, d.0 == data { return d.1 }
        let w = BallTexture.w, h = BallTexture.h
        guard let img = UIImage(data: data)?.cgImage else { return nil }
        var px = [UInt8](repeating: 0, count: w * h * 4)
        let ok = px.withUnsafeMutableBytes { buf -> Bool in
            guard let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard ok else { return nil }
        // Undo the premultiply so colours blend back exactly.
        for k in 0..<(w * h) {
            let a = Int(px[k * 4 + 3])
            if a > 0 && a < 255 {
                for c in 0..<3 { px[k * 4 + c] = UInt8(min(255, Int(px[k * 4 + c]) * 255 / a)) }
            }
        }
        decoded = (data, px)
        return px
    }

    /// Store a drawing (nil if it's empty).
    static func encode(_ px: [UInt8]) -> Data? {
        let w = BallTexture.w, h = BallTexture.h
        var any = false
        var pre = px
        for k in 0..<(w * h) {
            let a = Int(px[k * 4 + 3])
            if a > 0 { any = true }
            for c in 0..<3 { pre[k * 4 + c] = UInt8(Int(px[k * 4 + c]) * a / 255) }
        }
        guard any, let img = BallTexture.cgImage(pre, alpha: true) else { return nil }
        let data = UIImage(cgImage: img).pngData()
        if let data { decoded = (data, px) }
        return data
    }
}
