import RealityKit
import UIKit

/// Golf-ball dimples, made once in code: a shading map (slightly darker in each dimple) and a
/// normal map so light catches the dimple edges. Laid out for RealityKit's generated sphere.
@MainActor
enum BallTexture {
    private static let w = 512, h = 256

    /// Depth of the dimple under each texel, 0 (none) to 1 (centre of a dimple).
    private static let depth: [Float] = {
        // ~330 dimples spread evenly over the ball (a Fibonacci sphere).
        let n = 330
        var pts: [SIMD3<Float>] = []
        let golden = Float.pi * (3 - 5.0.squareRoot().float)
        for i in 0..<n {
            let y = 1 - 2 * (Float(i) + 0.5) / Float(n), r = (1 - y * y).squareRoot(), a = golden * Float(i)
            pts.append([r * cos(a), y, r * sin(a)])
        }
        pts.sort { $0.y < $1.y }
        let ys = pts.map(\.y)
        let rad: Float = 0.088, cosRad = cos(rad), band = sin(rad) + 0.01
        var out = [Float](repeating: 0, count: w * h)
        for j in 0..<h {
            let phi = (Float(j) + 0.5) / Float(h) * .pi
            let sp = sin(phi), cp = cos(phi)
            for i in 0..<w {
                let th = (Float(i) + 0.5) / Float(w) * 2 * .pi
                let d = SIMD3<Float>(sp * cos(th), cp, sp * sin(th))
                // Only dimples at about the same height can touch this texel.
                var best: Float = -1
                var lo = 0, hi = ys.count
                while lo < hi { let m = (lo + hi) / 2; if ys[m] < cp - band { lo = m + 1 } else { hi = m } }
                var k = lo
                while k < ys.count && ys[k] <= cp + band {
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

    static let shading: TextureResource? = image { i, j in
        let v = UInt8(255 * (1 - 0.2 * depth[j * w + i]))
        return (v, v, v)
    }.flatMap { try? TextureResource(image: $0, options: .init(semantic: .color)) }

    static let normal: TextureResource? = image { i, j in
        let l = depth[j * w + (i + w - 1) % w], r = depth[j * w + (i + 1) % w]
        let u = depth[max(0, j - 1) * w + i], dn = depth[min(h - 1, j + 1) * w + i]
        let k: Float = 1.6
        var nv = SIMD3<Float>((r - l) * k, (dn - u) * k, 1)
        nv = simd_normalize(nv)
        return (UInt8(127.5 + nv.x * 127), UInt8(127.5 + nv.y * 127), UInt8(127.5 + nv.z * 127))
    }.flatMap { try? TextureResource(image: $0, options: .init(semantic: .normal)) }

    private static func image(_ px: (Int, Int) -> (UInt8, UInt8, UInt8)) -> CGImage? {
        var bytes = [UInt8](repeating: 255, count: w * h * 4)
        for j in 0..<h {
            for i in 0..<w {
                let c = px(i, j), o = (j * w + i) * 4
                bytes[o] = c.0; bytes[o + 1] = c.1; bytes[o + 2] = c.2
            }
        }
        guard let provider = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
                       space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    private static var cache: (BallDesign, TextureResource)?

    /// A dimpled ball material with the design's colours and pattern painted on.
    static func material(_ design: BallDesign) -> RealityKit.Material {
        if design.pattern == .plain { return material(design.body) }
        var tex: TextureResource?
        if let c = cache, c.0 == design { tex = c.1 } else {
            func rgb(_ hex: String) -> SIMD3<Float> {
                var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
                UIColor(hex: hex).getRed(&r, green: &g, blue: &b, alpha: &a)
                return [Float(r), Float(g), Float(b)]
            }
            let body = rgb(design.body), accent = rgb(design.accent)
            tex = image { i, j in
                // 3 x 3 samples per texel, so pattern edges come out smooth rather than stepped.
                var k: Float = 0
                for sj in 0..<3 {
                    for si in 0..<3 {
                        let phi = (Float(j) + (Float(sj) + 0.5) / 3) / Float(h) * .pi
                        let th = (Float(i) + (Float(si) + 0.5) / 3) / Float(w) * 2 * .pi
                        if design.isAccent(sin(phi) * cos(th), cos(phi), sin(phi) * sin(th)) { k += 1 }
                    }
                }
                k /= 9
                let c = (body + (accent - body) * k) * (1 - 0.2 * depth[j * w + i])
                return (UInt8(min(255, c.x * 255)), UInt8(min(255, c.y * 255)), UInt8(min(255, c.z * 255)))
            }.flatMap { try? TextureResource(image: $0, options: .init(semantic: .color)) }
            if let tex { cache = (design, tex) }
        }
        var m = PhysicallyBasedMaterial()
        if let tex { m.baseColor = .init(tint: .white, texture: .init(tex)) } else { m.baseColor = .init(tint: UIColor(hex: design.body)) }
        if let normal { m.normal = .init(texture: .init(normal)) }
        m.roughness = 0.55
        m.metallic = 0.0
        return m
    }

    /// A dimpled ball material in the given colour.
    static func material(_ hex: String) -> RealityKit.Material {
        var m = PhysicallyBasedMaterial()
        if let shading {
            m.baseColor = .init(tint: UIColor(hex: hex), texture: .init(shading))
        } else {
            m.baseColor = .init(tint: UIColor(hex: hex))
        }
        if let normal { m.normal = .init(texture: .init(normal)) }
        m.roughness = 0.55
        m.metallic = 0.0
        return m
    }
}

private extension Double { var float: Float { Float(self) } }
