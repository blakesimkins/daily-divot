import Foundation

@inline(__always) func clamp(_ v: Double, _ a: Double, _ b: Double) -> Double { v < a ? a : (v > b ? b : v) }
@inline(__always) func lerp(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }
@inline(__always) func smoothstep(_ a: Double, _ b: Double, _ x: Double) -> Double {
    let t = clamp((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)
}
/// Same algorithm as JavaScript's Math.hypot in V8 (scaled, Kahan-compensated),
/// so results match the web game to the last bit.
func hyp(_ a: Double, _ b: Double) -> Double { hypV8(abs(a), abs(b), 0, count: 2) }
func hyp(_ a: Double, _ b: Double, _ c: Double) -> Double { hypV8(abs(a), abs(b), abs(c), count: 3) }

@inline(__always) private func hypV8(_ a: Double, _ b: Double, _ c: Double, count: Int) -> Double {
    if a.isInfinite || b.isInfinite || c.isInfinite { return .infinity }
    if a.isNaN || b.isNaN || c.isNaN { return .nan }
    let m = max(a, b, c)
    if m == 0 { return 0 }
    var sum = 0.0, comp = 0.0
    @inline(__always) func add(_ v: Double) {
        let n = v / m
        let summand = n * n - comp
        let pre = sum + summand
        comp = (pre - sum) - summand
        sum = pre
    }
    add(a); add(b)
    if count == 3 { add(c) }
    return sum.squareRoot() * m
}

public struct Vec3: Equatable, Codable, Sendable {
    public var x: Double, y: Double, z: Double
    public init(_ x: Double, _ y: Double, _ z: Double) { self.x = x; self.y = y; self.z = z }
    public static let zero = Vec3(0, 0, 0)
}
